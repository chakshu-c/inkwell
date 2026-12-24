import AppKit
import Carbon.HIToolbox

/// A key combination that works whichever app you're in.
public struct Shortcut: Codable, Equatable, Sendable {
    public struct Modifiers: OptionSet, Codable, Equatable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
    }

    public var keyCode: Int
    public var modifiers: Modifiers
    /// The key as printed on your keyboard.
    public var label: String

    public init(keyCode: Int, modifiers: Modifiers, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }

    /// Nil unless Control, Option or Command is held, so ordinary typing can't be taken over.
    public init?(event: NSEvent) {
        var modifiers: Modifiers = []
        if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
        if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
        guard !modifiers.isDisjoint(with: [.control, .option, .command]) else { return nil }
        self.init(keyCode: Int(event.keyCode), modifiers: modifiers, label: Self.label(for: event))
    }

    public var text: String {
        (modifiers.contains(.control) ? "⌃" : "")
            + (modifiers.contains(.option) ? "⌥" : "")
            + (modifiers.contains(.shift) ? "⇧" : "")
            + (modifiers.contains(.command) ? "⌘" : "")
            + label
    }

    var carbonModifiers: UInt32 {
        var flags = 0
        if modifiers.contains(.control) { flags |= controlKey }
        if modifiers.contains(.option) { flags |= optionKey }
        if modifiers.contains(.shift) { flags |= shiftKey }
        if modifiers.contains(.command) { flags |= cmdKey }
        return UInt32(flags)
    }

    private static func label(for event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return, kVK_ANSI_KeypadEnter: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_Escape: return "⎋"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_Home: return "↖"
        case kVK_End: return "↘"
        case kVK_PageUp: return "⇞"
        case kVK_PageDown: return "⇟"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default:
            let plain = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? "?"
            return plain.uppercased()
        }
    }
}

/// New ones go at the end, since macOS knows them by their place in this list.
public enum ShortcutAction: String, Choice, CodingKeyRepresentable {
    case toggleTimer, toggleMini, toggleSeeThrough, toggleOverlay, sayAim, openDiary, openWindow, takeBreak, addTime, endSession

    public var name: String {
        switch self {
        case .toggleTimer: return "Start, pause or resume"
        case .toggleMini: return "Full screen and back"
        case .toggleSeeThrough: return "See-through and back"
        case .toggleOverlay: return "Show or hide the timer"
        case .sayAim: return "Say what I'm working on"
        case .openDiary: return "Open the diary"
        case .openWindow: return "Open the Inkwell window"
        case .takeBreak: return "Take or skip a break"
        case .addTime: return "Add time"
        case .endSession: return "End the session"
        }
    }
}

extension Shortcut {
    /// The ones you start out with. The rest can be set in Settings.
    static let starters: [ShortcutAction: Shortcut] = {
        let keys: [(ShortcutAction, Int, String)] = [
            (.toggleTimer, kVK_ANSI_P, "P"), (.toggleMini, kVK_ANSI_M, "M"), (.toggleSeeThrough, kVK_ANSI_S, "S"),
            (.toggleOverlay, kVK_ANSI_I, "I"), (.sayAim, kVK_ANSI_W, "W"), (.openDiary, kVK_ANSI_D, "D"),
        ]
        return Dictionary(uniqueKeysWithValues: keys.map { ($0, Shortcut(keyCode: $1, modifiers: [.control, .option, .command], label: $2)) })
    }()
}

/// Registers the shortcuts with macOS. This needs no accessibility permission, because the
/// system only tells the app about these exact combinations and nothing else you type.
@MainActor
final class HotKeys {
    var onPress: (ShortcutAction) -> Void = { _ in }

    private var registered: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private nonisolated static let signature: OSType = 0x494E_4B57 // "INKW"

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &id
            )
            guard status == noErr, id.signature == HotKeys.signature, id.id < ShortcutAction.allCases.count else {
                return OSStatus(eventNotHandledErr)
            }
            let action = ShortcutAction.allCases[Int(id.id)]
            let keys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { keys.onPress(action) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Takes over these shortcuts and lets go of the old ones. Returns the ones macOS
    /// refused, usually because another app already has them.
    func use(_ shortcuts: [ShortcutAction: Shortcut]) -> Set<ShortcutAction> {
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        var refused: Set<ShortcutAction> = []
        for (index, action) in ShortcutAction.allCases.enumerated() {
            guard let shortcut = shortcuts[action] else { continue }
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(shortcut.keyCode), shortcut.carbonModifiers,
                EventHotKeyID(signature: Self.signature, id: UInt32(index)),
                GetEventDispatcherTarget(), 0, &reference
            )
            if status == noErr, let reference {
                registered.append(reference)
            } else {
                refused.insert(action)
            }
        }
        return refused
    }
}
