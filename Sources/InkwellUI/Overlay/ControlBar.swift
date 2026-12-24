import InkwellCore
import SwiftUI

/// The buttons on the cover. What's offered depends on what the timer is doing.
struct ControlBar: View {
    @ObservedObject private var model: AppModel
    @ObservedObject private var engine: TimerEngine
    private let settings: SettingsStore
    private let theme: InkTheme

    @State private var isNamingSubject = false
    @State private var newSubject = ""
    @FocusState private var nameIsFocused: Bool

    init(model: AppModel, theme: InkTheme) {
        self.model = model
        engine = model.engine
        settings = model.settings
        self.theme = theme
    }

    var body: some View {
        Plate(theme: theme, padding: 9) {
            HStack(spacing: 6) {
                if isNamingSubject {
                    subjectField
                } else if engine.status == .ready {
                    if engine.phase.isBreak { breakReady } else { focusReady }
                } else {
                    running
                }
                Rectangle()
                    .fill(theme.onPlate.color.opacity(0.18))
                    .frame(width: 1, height: 26)
                    .padding(.horizontal, 6)
                utilities
            }
        }
        .fixedSize()
    }

    // MARK: Before starting

    @ViewBuilder private var focusReady: some View {
        SubjectMenu(model: model, theme: theme) {
            newSubject = ""
            isNamingSubject = true
        }
        LengthMenu(model: model, theme: theme)
        Button("Start focus") { model.toggleTimer() }
            .buttonStyle(PlateButtonStyle(theme: theme, isProminent: true))
        if engine.blocksDone > 0 { endButton }
    }

    @ViewBuilder private var breakReady: some View {
        Button("Start break") { model.toggleTimer() }
            .buttonStyle(PlateButtonStyle(theme: theme, isProminent: true))
        Button("Skip break") { model.takeOrSkipBreak() }.buttonStyle(PlateButtonStyle(theme: theme))
        endButton
    }

    private var subjectField: some View {
        HStack(spacing: 6) {
            Text("New subject").font(.system(size: 16, weight: .medium)).padding(.leading, 10)
            TextField("New subject", text: $newSubject, prompt: Text("Organic chemistry"))
                .textFieldStyle(.plain)
                .labelsHidden()
                .font(.system(size: 16))
                .padding(.horizontal, 12)
                .frame(width: 260, height: 40)
                .background(theme.onPlate.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .focused($nameIsFocused)
                .onSubmit(addSubject)
                .onExitCommand { isNamingSubject = false }
                .onAppear { nameIsFocused = true }
            Button("Add subject", action: addSubject)
                .buttonStyle(PlateButtonStyle(theme: theme, isProminent: true))
            Button("Cancel") { isNamingSubject = false }.buttonStyle(PlateButtonStyle(theme: theme))
        }
        .foregroundStyle(theme.onPlate.color)
    }

    private func addSubject() {
        model.addAndChooseSubject(named: newSubject)
        isNamingSubject = false
    }

    // MARK: While timing

    @ViewBuilder private var running: some View {
        Button(engine.status.isPaused ? "Resume" : "Pause") { model.toggleTimer() }
            .buttonStyle(PlateButtonStyle(theme: theme, isProminent: true))
        if engine.phase.isBreak {
            Button("Skip break") { model.takeOrSkipBreak() }.buttonStyle(PlateButtonStyle(theme: theme))
        } else if engine.plan.takesBreaks {
            Button("Take a break") { model.takeOrSkipBreak() }.buttonStyle(PlateButtonStyle(theme: theme))
        }
        if engine.duration != nil {
            Button("Add \(settings.addMinutes) min") { model.addTime() }.buttonStyle(PlateButtonStyle(theme: theme))
        }
        endButton
    }

    private var endButton: some View {
        Button("End session") { model.endSession() }
            .buttonStyle(PlateButtonStyle(theme: theme))
            .help("Stops the timer and saves the time so far")
    }

    // MARK: Always there

    @ViewBuilder private var utilities: some View {
        if engine.status != .ready {
            iconButton("See through the timer", "square.dashed", shortcut: .toggleSeeThrough) { model.toggleSeeThrough() }
        }
        iconButton("Shrink to the corner", "arrow.down.right.and.arrow.up.left", shortcut: .toggleMini) { model.show(as: .mini) }
        iconButton("Open the Inkwell window", "book.fill", shortcut: .openWindow) { model.openWindow(nil) }
        iconButton("Settings", "gearshape.fill") { model.openSettings(nil) }
        iconButton("Hide the timer", "chevron.down", shortcut: .toggleOverlay) { model.hideOverlay() }
    }

    private func iconButton(_ name: String, _ symbol: String, shortcut: ShortcutAction? = nil, action: @escaping () -> Void) -> some View {
        let keys = shortcut.flatMap { settings.shortcuts[$0]?.text }
        return Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(width: 18)
        }
        .buttonStyle(PlateButtonStyle(theme: theme, sidePadding: 12))
        .accessibilityLabel(name)
        .help(keys.map { "\(name) (\($0))" } ?? name)
    }
}

/// Which subject the time goes to.
struct SubjectMenu: View {
    @ObservedObject private var model: AppModel
    @ObservedObject private var engine: TimerEngine
    @ObservedObject private var log: StudyLog
    private let theme: InkTheme
    private let style: PlateButtonStyle
    /// Nil leaves out "New subject".
    private let addNew: (() -> Void)?

    init(model: AppModel, theme: InkTheme, style: PlateButtonStyle? = nil, addNew: (() -> Void)? = nil) {
        self.model = model
        engine = model.engine
        log = model.log
        self.theme = theme
        self.style = style ?? PlateButtonStyle(theme: theme)
        self.addNew = addNew
    }

    var body: some View {
        Menu {
            Picker("Subject", selection: Binding(get: { engine.subjectID }, set: { model.choose(subject: $0) })) {
                ForEach(log.activeSubjects) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            if let addNew { Button("New subject…", action: addNew) }
            Button("Edit subjects…") { model.openSettings(.subjects) }
        } label: {
            MenuLabel(text: model.subjectName, fontSize: style.fontSize)
        }
        .plateMenu(style)
        .help("What the time counts towards")
    }
}

/// How long to focus and rest.
struct LengthMenu: View {
    let model: AppModel
    let theme: InkTheme
    var style: PlateButtonStyle?
    /// Just the length, for when there's little room.
    var isShort = false

    var body: some View {
        let settings = model.settings, plan = settings.plan
        let style = style ?? PlateButtonStyle(theme: theme)
        Menu {
            ForEach(settings.presets) { preset in
                Button { preset.apply(to: &settings.plan) } label: {
                    if preset.matches(plan) { Label(preset.name, systemImage: "checkmark") } else { Text(preset.name) }
                }
            }
            Divider()
            Button("Choose your own lengths…") { model.openSettings(.timer) }
        } label: {
            MenuLabel(text: isShort ? (plan.style == .blocks ? TimeText.amount(plan.focus) : "Count up") : LengthPreset.describe(plan), fontSize: style.fontSize)
        }
        .plateMenu(style)
        .help("How long to focus and rest")
    }
}

private struct MenuLabel: View {
    let text: String
    let fontSize: CGFloat

    var body: some View {
        HStack(spacing: fontSize * 0.4) {
            Text(text).lineLimit(1).truncationMode(.tail).frame(maxWidth: fontSize * 16)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: fontSize * 0.68, weight: .semibold)).opacity(0.65)
        }
        .fixedSize()
    }
}

struct PlateButtonStyle: ButtonStyle {
    let theme: InkTheme
    var isProminent = false
    var isSelected = false
    var height: CGFloat = 40
    var sidePadding: CGFloat = 16
    var fontSize: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        PlateButton(style: self, configuration: configuration)
    }

    private struct PlateButton: View {
        let style: PlateButtonStyle
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            let ink = style.theme.onPlate.color
            configuration.label
                .font(.system(size: style.fontSize, weight: style.isProminent ? .semibold : .medium))
                .foregroundStyle(style.isProminent ? style.theme.plate.color : ink)
                .padding(.horizontal, style.sidePadding)
                .frame(height: style.height)
                .background(fill(ink), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onHover { isHovered = $0 }
        }

        private func fill(_ ink: Color) -> Color {
            if style.isProminent { return ink.opacity(configuration.isPressed ? 0.78 : isHovered ? 0.88 : 1) }
            if configuration.isPressed { return ink.opacity(0.2) }
            if style.isSelected { return ink.opacity(0.16) }
            return ink.opacity(isHovered ? 0.09 : 0)
        }
    }
}

private extension View {
    func plateMenu(_ style: PlateButtonStyle) -> some View {
        menuStyle(.button)
            .buttonStyle(style)
            .menuIndicator(.hidden)
            .fixedSize()
    }
}
