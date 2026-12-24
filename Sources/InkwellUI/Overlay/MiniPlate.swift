import InkwellCore
import SwiftUI

/// What opens beside the mini timer: what you're working on, the exact time, and the buttons
/// you've chosen.
struct MiniPlate: View {
    @ObservedObject private var model: AppModel
    @ObservedObject private var engine: TimerEngine
    @ObservedObject private var form: MiniPlateForm
    private let settings: SettingsStore
    private let resized: (CGSize) -> Void

    @Environment(\.colorScheme) private var colorScheme

    static let width = 316.0

    init(model: AppModel, form: MiniPlateForm, resized: @escaping (CGSize) -> Void) {
        self.model = model
        self.form = form
        engine = model.engine
        settings = model.settings
        self.resized = resized
    }

    var body: some View {
        let theme = settings.theme(systemIsDark: colorScheme == .dark, subject: engine.subjectID)
        Plate(theme: theme, radius: 14, padding: form.isLabel ? 0 : 10) {
            if form.isLabel {
                Text(settings.aim)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .frame(maxWidth: 220)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            } else {
                VStack(alignment: .leading, spacing: 9) { controls(theme) }
                    .frame(width: Self.width)
            }
        }
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resized($0) }
    }

    @ViewBuilder private func controls(_ theme: InkTheme) -> some View {
        if let note { Text(note).font(.system(size: 13)).padding(.horizontal, 6).fixedSize(horizontal: false, vertical: true) }
        if let review = model.review {
            ReviewQuestion(model: model, review: review, theme: theme).padding(.horizontal, 6)
            Rectangle().fill(theme.onPlate.color.opacity(0.14)).frame(height: 1)
        } else if engine.phase == .focus || model.question != nil {
            aim(theme).padding(.horizontal, 6)
        }
        HStack(spacing: 2) {
            if engine.status == .ready, engine.phase == .focus {
                SubjectMenu(model: model, theme: theme, style: small(theme))
                LengthMenu(model: model, theme: theme, style: small(theme), isShort: true)
            } else {
                // The time matters most, so the name goes first when there isn't room for both.
                ViewThatFits(in: .horizontal) {
                    ForEach(details, id: \.self) { Text($0).fixedSize() }
                }
                .font(.system(size: 13))
                .monospacedDigit()
                .padding(.leading, 6)
            }
            Spacer(minLength: 6)
            buttons(theme)
        }
    }

    private func small(_ theme: InkTheme) -> PlateButtonStyle { PlateButtonStyle(theme: theme, height: 30, sidePadding: 6, fontSize: 13) }

    @ViewBuilder private func aim(_ theme: InkTheme) -> some View {
        if model.question != nil || engine.status == .ready {
            AimField(model: model, theme: theme)
        } else {
            // While it counts it's there to be read. Click it to change it.
            Button { model.ask() } label: {
                Text(settings.aim.isEmpty ? settings.aimQuestion : settings.aim)
                    .font(.system(size: 16, weight: .semibold))
                    .opacity(settings.aim.isEmpty ? 0.5 : 1)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Click to change it")
        }
    }

    // MARK: Words

    /// Why the timer isn't running, or what just happened.
    private var note: String? {
        if model.isWaitingForYou, model.review == nil { return model.faceState.note }
        if engine.overtime != nil { return "Time's up. Take your break when you're ready." }
        return nil
    }

    /// What it's timing and for how long, then shorter ways to say it.
    private var details: [String] {
        let state = model.faceState
        let name = engine.phase.isBreak ? model.breakName : model.subjectName
        let time = engine.status == .ready ? TimeText.amount(engine.duration ?? 0) : state.clockInWords
        return ["\(name), \(time)", time, state.clock]
    }

    // MARK: Buttons

    @ViewBuilder private func buttons(_ theme: InkTheme) -> some View {
        let chosen = settings.plateButtons
        if engine.status != .ready {
            if chosen.contains(.takeBreak), engine.phase.isBreak || engine.plan.takesBreaks {
                let isBreak = engine.phase.isBreak
                iconButton(isBreak ? "Skip break" : "Take a break", isBreak ? "forward.end.fill" : "cup.and.saucer.fill", theme, .takeBreak) { model.takeOrSkipBreak() }
            }
            if chosen.contains(.addTime), engine.duration != nil {
                iconButton("Add \(settings.addMinutes) min", "plus", theme, .addTime) { model.addTime() }
            }
            if chosen.contains(.end) { iconButton("End session", "stop.fill", theme, .endSession) { model.endSession() } }
            if chosen.contains(.seeThrough) { iconButton("See-through", "square.dashed", theme, .toggleSeeThrough) { model.toggleSeeThrough() } }
        }
        if chosen.contains(.window) { iconButton("Open the Inkwell window", "macwindow", theme, .openWindow) { model.openWindow(nil) } }
        if chosen.contains(.diary) { iconButton("Open the diary", "book.fill", theme, .openDiary) { model.openWindow(.diary) } }
        if chosen.contains(.fullScreen) { iconButton("Full screen", "arrow.up.left.and.arrow.down.right", theme, .toggleMini) { model.show(as: .cover) } }
        if chosen.contains(.settings) { iconButton("Settings", "gearshape.fill", theme) { model.openSettings(nil) } }
        mainButton(theme)
    }

    @ViewBuilder private func mainButton(_ theme: InkTheme) -> some View {
        switch engine.status {
        case .running where model.question != nil:
            wordButton("Save", theme) { model.answer(model.draft.text) }
        case .running:
            iconButton("Pause", "pause.fill", theme, .toggleTimer) { model.toggleTimer() }
        case .paused:
            wordButton("Resume", theme) { model.toggleTimer() }
        case .ready:
            wordButton("Start", theme) { model.toggleTimer() }
        }
    }

    private func wordButton(_ name: String, _ theme: InkTheme, action: @escaping () -> Void) -> some View {
        Button(name, action: action)
            .buttonStyle(PlateButtonStyle(theme: theme, isProminent: true, height: 32, sidePadding: 12, fontSize: 14))
    }

    private func iconButton(_ name: String, _ symbol: String, _ theme: InkTheme, _ shortcut: ShortcutAction? = nil, action: @escaping () -> Void) -> some View {
        let keys = shortcut.flatMap { settings.shortcuts[$0]?.text }
        return Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 18)
        }
        .buttonStyle(PlateButtonStyle(theme: theme, height: 32, sidePadding: 7))
        .accessibilityLabel(name)
        .help(keys.map { "\(name) (\($0))" } ?? name)
    }
}

/// Whether the plate shows everything, or only the phrase.
@MainActor
final class MiniPlateForm: ObservableObject {
    @Published var isLabel = false
}
