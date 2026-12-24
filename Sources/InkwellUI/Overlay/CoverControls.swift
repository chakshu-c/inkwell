import AppKit
import InkwellCore
import SwiftUI

/// Whether the buttons on the cover are showing. They fade once the pointer has been still
/// for a while, and come back when it moves.
@MainActor
final class Wakefulness: ObservableObject {
    @Published private(set) var isAwake = true
    @Published var pointerIsOnControls = false
    private let model: AppModel
    private var dozing: Task<Void, Never>?
    private var lastPointer: CGPoint?

    init(model: AppModel) { self.model = model }

    func pointerMoved(to point: CGPoint, isClick: Bool) {
        if isClick { model.noticed() }
        if isClick || lastPointer.map({ hypot(point.x - $0.x, point.y - $0.y) > 2 }) ?? false { wake() }
        lastPointer = point
    }

    func wake() {
        if !isAwake { isAwake = true }
        dozing?.cancel()
        dozing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.model.settings.values.controlsLinger ?? 3))
            guard !Task.isCancelled, let self else { return }
            isAwake = false
            if model.engine.status == .running, !pointerIsOnControls { NSCursor.setHiddenUntilMouseMoves(true) }
        }
    }

    func stop() { dozing?.cancel() }
}

/// Everything you can press on the cover.
struct CoverControls: View {
    @ObservedObject private var model: AppModel
    @ObservedObject private var engine: TimerEngine
    @ObservedObject private var wakefulness: Wakefulness
    private let settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme

    init(model: AppModel, wakefulness: Wakefulness) {
        self.model = model
        self.wakefulness = wakefulness
        engine = model.engine
        settings = model.settings
    }

    var body: some View {
        let theme = settings.theme(systemIsDark: colorScheme == .dark, subject: engine.subjectID)
        let isShown = engine.status != .running || wakefulness.isAwake || wakefulness.pointerIsOnControls
            || model.question != nil || model.review != nil || NSWorkspace.shared.isVoiceOverEnabled
        ZStack(alignment: .bottom) {
            // Gone rather than invisible, or they'd be worked out again every second.
            if isShown { controls(theme).transition(.opacity) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.easeOut(duration: 0.2), value: isShown)
    }

    private func controls(_ theme: InkTheme) -> some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            if let review = model.review {
                Plate(theme: theme) { ReviewQuestion(model: model, review: review, theme: theme).frame(width: 420) }
            } else if engine.phase == .focus, engine.status == .ready || model.question != nil {
                Plate(theme: theme) { AimField(model: model, theme: theme, fontSize: 19).frame(width: 520) }
            }
            ControlBar(model: model, theme: theme)
            if engine.status == .ready {
                Text(hint)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle((model.faceState.inkLevel < 0.5 ? theme.onPaper : theme.onInk).color)
            }
        }
        .onHover { wakefulness.pointerIsOnControls = $0 }
        .padding(.bottom, 52)
        .frame(maxWidth: .infinity)
    }

    private var hint: String {
        switch settings.escape {
        case .mini: return "Space starts and pauses. Esc shrinks the timer into the corner."
        case .hide: return "Space starts and pauses. Esc hides the timer."
        case .nothing: return "Space starts and pauses."
        }
    }
}

/// The card that controls sit on.
struct Plate<Content: View>: View {
    let theme: InkTheme
    var radius: CGFloat = 17
    var padding: CGFloat = 14
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .padding(padding)
            .background(theme.plate.color, in: shape)
            .overlay(shape.strokeBorder(theme.onPlate.color.opacity(0.16)))
            .foregroundStyle(theme.onPlate.color)
            .tint(theme.onPlate.color)
            .environment(\.colorScheme, theme.isDark ? .dark : .light)
    }
}
