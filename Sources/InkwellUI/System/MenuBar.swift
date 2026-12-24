import AppKit
import Combine
import InkwellCore

/// The icon and time in the menu bar.
@MainActor
final class MenuBar {
    private let model: AppModel
    private let menu: TimerMenu
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var subscriptions: Set<AnyCancellable> = []
    private var drawnLevel: Int?
    private var drawnText = ""

    init(model: AppModel) {
        self.model = model
        menu = TimerMenu(model: model)
        item.menu = menu.menu
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        item.button?.setAccessibilityLabel("Inkwell")

        model.engine.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)
        model.settings.onChange { [weak self] old, new in
            if old.menuBar != new.menuBar || old.aim != new.aim || old.showsTimeSoFar != new.showsTimeSoFar || old.fillsUp != new.fillsUp { self?.refresh() }
        }
        refresh()
    }

    private func refresh() {
        let style = model.settings.values.menuBar
        // Opening the app again still gets you to everything.
        if item.isVisible != (style != .nothing) { item.isVisible = style != .nothing }
        guard style != .nothing else { return }

        let state = model.faceState
        let time = state.isReady || style == .icon ? "" : state.clock
        let aim = style == .timeAndAim && !state.phase.isBreak ? String(state.aim.prefix(40)) : ""
        let text = [aim, time].filter { !$0.isEmpty }.joined(separator: "  ")
        // There always has to be something to click.
        let hasIcon = style != .time || text.isEmpty
        let level = hasIcon ? Int((state.inkLevel * 10).rounded(.up)) : nil
        if level != drawnLevel || (hasIcon && item.button?.image == nil) {
            drawnLevel = level
            item.button?.image = level.map { Self.well(level: Double($0) / 10) }
        }
        let title = hasIcon && !text.isEmpty ? " " + text : text
        if title != drawnText {
            drawnText = title
            item.button?.title = title
        }
        item.button?.appearsDisabled = state.status.isPaused
    }

    /// A tiny well, as full as the real one.
    private static func well(level: Double) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            let glass = NSRect(x: 2.25, y: 1.25, width: 11.5, height: 13.5)
            let outline = NSBezierPath(roundedRect: glass, xRadius: 3.2, yRadius: 3.2)
            outline.lineWidth = 1.5
            NSColor.black.setStroke()
            outline.stroke()
            let inside = glass.insetBy(dx: 2.1, dy: 2.1)
            NSBezierPath(roundedRect: inside, xRadius: 1.4, yRadius: 1.4).addClip()
            NSColor.black.setFill()
            NSRect(x: inside.minX, y: inside.minY, width: inside.width, height: inside.height * level).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The menu behind the icon in the menu bar, and behind a right-click on the mini timer.
@MainActor
final class TimerMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
    }

    /// Rebuilt each time it opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let engine = model.engine
        let shortcuts = model.settings.values.shortcuts

        func add(_ title: String, _ shortcut: Shortcut? = nil, in target: NSMenu? = nil, action: @escaping () -> Void) {
            let item = ActionItem(title: title, run: action)
            if let shortcut { item.show(shortcut) }
            (target ?? menu).addItem(item)
        }

        let heading = NSMenuItem(title: summary, action: nil, keyEquivalent: "")
        heading.isEnabled = false
        menu.addItem(heading)
        menu.addItem(.separator())

        let breakKeys = shortcuts[.takeBreak]
        switch engine.status {
        case .ready: add(engine.phase.isBreak ? "Start Break" : "Start Focus", shortcuts[.toggleTimer]) { [model] in model.toggleTimer() }
        case .running: add("Pause", shortcuts[.toggleTimer]) { [model] in model.toggleTimer() }
        case .paused: add("Resume", shortcuts[.toggleTimer]) { [model] in model.toggleTimer() }
        }
        if engine.phase.isBreak {
            add("Skip Break", breakKeys) { [model] in model.takeOrSkipBreak() }
        } else if engine.status != .ready, engine.plan.takesBreaks {
            add("Take a Break", breakKeys) { [model] in model.takeOrSkipBreak() }
        }
        if engine.status != .ready, engine.duration != nil {
            add("Add \(model.settings.addMinutes) Minutes", shortcuts[.addTime]) { [model] in model.addTime() }
        }
        if !engine.isIdle { add("End Session", shortcuts[.endSession]) { [model] in model.endSession() } }
        menu.addItem(.separator())

        add(model.settings.aim.isEmpty ? "Say What You're Working On…" : "Change What You're Working On…", shortcuts[.sayAim]) { [model] in model.ask() }

        func submenu(_ title: String, fill: (NSMenu) -> Void) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let inner = NSMenu()
            fill(inner)
            item.submenu = inner
            menu.addItem(item)
        }
        submenu("Subject") { inner in
            for subject in model.log.activeSubjects {
                add(subject.name, in: inner) { [model] in model.choose(subject: subject.id) }
                inner.items.last?.state = subject.id == engine.subjectID ? .on : .off
            }
            inner.addItem(.separator())
            add("Edit Subjects…", in: inner) { [model] in model.openSettings(.subjects) }
        }
        menu.addItem(.separator())

        let shown = model.isShowing ? model.presence : nil
        if shown != .mini { add("Mini Timer", shown == .cover ? shortcuts[.toggleMini] : nil) { [model] in model.show(as: .mini) } }
        if shown != .cover { add("Full Screen", shown == .mini ? shortcuts[.toggleMini] : nil) { [model] in model.show(as: .cover) } }
        if shown != .seeThrough, engine.status != .ready {
            add("See-Through", shortcuts[.toggleSeeThrough]) { [model] in model.show(as: .seeThrough) }
        }
        if shown != nil { add("Hide Timer", shortcuts[.toggleOverlay]) { [model] in model.hideOverlay() } }
        if shown == .mini {
            submenu("Size") { inner in
                for (name, size) in MiniSize.named {
                    add(name, in: inner) { [model] in model.settings.miniSize = size }
                    inner.items.last?.state = model.settings.miniSize == size ? .on : .off
                }
                inner.addItem(.separator())
                add("Choose Your Own…", in: inner) { [model] in model.openSettings(.mini) }
            }
            submenu("Corner") { inner in
                for corner in ScreenCorner.allCases {
                    add(corner.name, in: inner) { [model] in model.settings.miniPlace.move(to: corner) }
                    inner.items.last?.state = model.settings.miniPlace.isTidily(in: corner) ? .on : .off
                }
                inner.addItem(.separator())
                add("Lock in Place", in: inner) { [model] in model.settings.miniIsLocked.toggle() }
                inner.items.last?.state = model.settings.miniIsLocked ? .on : .off
            }
        }
        menu.addItem(.separator())

        add("Open Inkwell", shortcuts[.openWindow]) { [model] in model.openWindow(nil) }
        add("Open Diary", shortcuts[.openDiary]) { [model] in model.openWindow(.diary) }
        add("Settings…") { [model] in model.openSettings(nil) }
        menu.addItem(.separator())
        add("Quit Inkwell") { NSApp.terminate(nil) }
    }

    private var summary: String {
        let state = model.faceState
        let name = state.phase.isBreak ? model.breakName : state.aim.isEmpty ? model.subjectName : String(state.aim.prefix(60))
        switch state.status {
        case .ready: return model.todayText
        case .running: return "\(name), \(state.clockInWords)"
        case .paused: return "\(name), paused at \(state.clock)"
        }
    }
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(title: String, key: String = "", run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(runAction), keyEquivalent: key)
        target = self
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError("Not used") }

    @objc private func runAction() { run() }

    /// Shows a system-wide shortcut beside the title.
    func show(_ shortcut: Shortcut) {
        guard shortcut.label.count == 1 else { return }
        keyEquivalent = shortcut.label.lowercased()
        var flags: NSEvent.ModifierFlags = []
        if shortcut.modifiers.contains(.control) { flags.insert(.control) }
        if shortcut.modifiers.contains(.option) { flags.insert(.option) }
        if shortcut.modifiers.contains(.shift) { flags.insert(.shift) }
        if shortcut.modifiers.contains(.command) { flags.insert(.command) }
        keyEquivalentModifierMask = flags
    }
}
