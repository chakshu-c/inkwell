import AppKit
import InkwellCore
import ServiceManagement
import SwiftUI

// MARK: - Timer

/// The lengths offered on the menus, to add to, change or remove.
struct PresetList: View {
    let settings: SettingsStore

    var body: some View {
        let presets = settings.presets
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 7) {
                GridRow {
                    Text("Focus")
                    Text("Short break")
                    Text("Long break")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                ForEach(presets) { preset in
                    GridRow {
                        if preset.focus == 0 {
                            Text("Until I stop")
                        } else {
                            MinutesField("Focus", minutes: value(preset, \.focus), range: 1...600)
                        }
                        MinutesField("Short break", minutes: value(preset, \.short), range: 1...240)
                        MinutesField("Long break", minutes: value(preset, \.long), range: 1...240)
                        Button { settings.presets.removeAll { $0.id == preset.id } } label: { Image(systemName: "minus.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .disabled(presets.count == 1)
                            .help("Take this off the menu")
                            .accessibilityLabel("Remove \(preset.name)")
                    }
                }
            }
            HStack {
                Button("Add a length") { settings.presets.append(LengthPreset(focus: 30, short: 5, long: 15)) }
                if !presets.contains(where: { $0.focus == 0 }) {
                    Button("Add counting up") { settings.presets.append(LengthPreset(focus: 0, short: 5, long: 15)) }
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// Looked up by its ID each time, since the line may have been removed by then.
    private func value(_ preset: LengthPreset, _ path: WritableKeyPath<LengthPreset, Int>) -> Binding<Int> {
        Binding(get: { settings.presets.first { $0.id == preset.id }?[keyPath: path] ?? preset[keyPath: path] }, set: { new in
            if let index = settings.presets.firstIndex(where: { $0.id == preset.id }) { settings.presets[index][keyPath: path] = new }
        })
    }
}

struct GoalSetting: View {
    let settings: SettingsStore

    var body: some View {
        let goal = settings.binding(\.goalMinutes)
        LabeledContent("Daily goal") {
            HStack(spacing: 10) {
                if goal.wrappedValue > 0 {
                    Text(TimeText.amount(TimeInterval(goal.wrappedValue * 60))).monospacedDigit()
                    Stepper("Daily goal", value: goal, in: 5...1200, step: goal.wrappedValue < 60 ? 5 : 15).labelsHidden()
                }
                Toggle("Daily goal", isOn: Binding(get: { goal.wrappedValue > 0 }, set: { goal.wrappedValue = $0 ? Preferences().goalMinutes : 0 }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
        }
    }
}

struct DaysOffSetting: View {
    let settings: SettingsStore

    var body: some View {
        let daysOff = settings.binding(\.daysOff)
        let calendar = Calendar.current
        LabeledContent("Days off") {
            HStack(spacing: 5) {
                ForEach(0..<7, id: \.self) { offset in
                    let day = (calendar.firstWeekday - 1 + offset) % 7 + 1
                    let isOff = daysOff.wrappedValue.contains(day)
                    Button {
                        if isOff { daysOff.wrappedValue.remove(day) } else { daysOff.wrappedValue.insert(day) }
                    } label: {
                        Text(calendar.veryShortStandaloneWeekdaySymbols[day - 1])
                            .font(.system(size: 12, weight: isOff ? .bold : .regular))
                            .frame(width: 25, height: 25)
                            .background(Circle().fill(.primary.opacity(isOff ? 0.16 : 0.04)))
                            .overlay(Circle().strokeBorder(.primary.opacity(isOff ? 0.7 : 0), lineWidth: 1.5))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(calendar.standaloneWeekdaySymbols[day - 1])
                    .accessibilityAddTraits(isOff ? .isSelected : [])
                }
            }
        }
    }
}

// MARK: - Mini timer

struct CornerSetting: View {
    let settings: SettingsStore

    var body: some View {
        let place = settings.binding(\.miniPlace)
        Picker("Corner", selection: Binding(get: { place.wrappedValue.corner }, set: { place.wrappedValue.move(to: $0) })) {
            ForEach(ScreenCorner.allCases) { Text($0.name).tag($0) }
        }
    }
}

struct EdgeSetting: View {
    let settings: SettingsStore

    var body: some View {
        let place = settings.binding(\.miniPlace), corner = place.wrappedValue.corner
        LabeledContent("Distance from the edges") {
            HStack(spacing: 14) {
                field(corner.isLeft ? "Left" : "Right", place.fromSide)
                field(corner.isBottom ? "Bottom" : "Top", place.fromTopOrBottom)
            }
        }
    }

    private func field(_ title: String, _ value: Binding<Double>) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(.secondary)
            MinutesField(title, minutes: Binding(get: { Int(value.wrappedValue.rounded()) }, set: { value.wrappedValue = Double($0) }), range: 0...2000, unit: "")
        }
    }
}

// MARK: - Subjects

struct SubjectList: View {
    let model: AppModel
    @ObservedObject private var log: StudyLog
    @State private var newName = ""
    @FocusState private var newNameIsFocused: Bool

    init(model: AppModel) {
        self.model = model
        log = model.log
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(log.activeSubjects) { subject in
                SubjectRow(settings: model.settings, subject: subject, canRemove: log.activeSubjects.count > 1) {
                    log.renameSubject(subject.id, to: $0)
                } remove: {
                    model.removeSubject(subject.id)
                }
            }
            HStack {
                TextField("New subject", text: $newName, prompt: Text("New subject")).labelsHidden().focused($newNameIsFocused).onSubmit(add)
                Button("Add subject", action: add).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 5)
        }
        .textFieldStyle(.roundedBorder)
        .padding(.vertical, 4)
    }

    private func add() {
        if log.addSubject(named: newName) != nil { newName = "" }
        newNameIsFocused = true
    }
}

private struct SubjectRow: View {
    let settings: SettingsStore
    let subject: Subject
    let canRemove: Bool
    let rename: (String) -> Void
    let remove: () -> Void

    @State private var name = ""
    @State private var picksInk = false
    @FocusState private var isFocused: Bool

    var body: some View {
        let own = settings.subjectInks[subject.id.uuidString]
        HStack {
            Button { picksInk = true } label: {
                Circle().fill(settings.inkUsed(for: subject.id).recipe.rgb.color)
                    .overlay(Circle().strokeBorder(.primary.opacity(0.18)))
                    .frame(width: 20, height: 20)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(own == nil ? "Give \(subject.name) an ink of its own" : "Ink for \(subject.name): \(own!.name)")
            .accessibilityLabel("Ink for \(subject.name)")
            .popover(isPresented: $picksInk, arrowEdge: .bottom) {
                InkSwatches(choice: Binding(
                    get: { settings.subjectInks[subject.id.uuidString] }, set: { settings.subjectInks[subject.id.uuidString] = $0 }
                ), unset: "The usual ink", unsetColor: settings.ink.recipe.rgb.color.opacity(0.35)).padding(14)
            }
            TextField("Name", text: $name)
                .labelsHidden()
                .focused($isFocused)
                .onSubmit(commit)
                .onChange(of: isFocused) { if !isFocused { commit() } }
                .onAppear { name = subject.name }
                .onChange(of: subject.name) { name = subject.name }
            Button("Remove", action: remove)
                .disabled(!canRemove)
                .help(canRemove ? "Take \(subject.name) off the menus" : "You need at least one subject")
        }
    }

    private func commit() {
        rename(name)
        if name.trimmingCharacters(in: .whitespaces).isEmpty { name = subject.name }
    }
}

// MARK: - Shortcuts

/// Click, then press the keys you want.
struct ShortcutSetting: View {
    @ObservedObject var model: AppModel
    let action: ShortcutAction

    @State private var isRecording = false
    @State private var needsModifier = false
    @State private var monitor: Any?

    var body: some View {
        let shortcut = model.settings.shortcuts[action]
        LabeledContent {
            HStack(spacing: 6) {
                Button { isRecording ? stop() : record() } label: {
                    Text(isRecording ? (needsModifier ? "Add ⌃, ⌥ or ⌘" : "Press the keys") : shortcut?.text ?? "Not set").frame(minWidth: 96)
                }
                .help(isRecording ? "Esc cancels" : "Change this shortcut")
                Button { set(nil) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .opacity(shortcut == nil || isRecording ? 0 : 1)
                    .disabled(shortcut == nil || isRecording)
                    .accessibilityLabel("Clear this shortcut")
                    .help("Clear this shortcut")
            }
        } label: {
            Text(action.name)
            if model.refusedShortcuts.contains(action) { Text("Another app already uses this. Choose a different one.") }
        }
        .onDisappear(perform: stop)
    }

    private func record() {
        isRecording = true
        needsModifier = false
        // Otherwise pressing the current shortcut would trigger it instead of recording it.
        model.shortcutsArePaused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53, event.modifierFlags.isDisjoint(with: [.control, .option, .command]) {
                stop()
            } else if let shortcut = Shortcut(event: event) {
                set(shortcut)
                stop()
            } else {
                needsModifier = true
            }
            return nil
        }
    }

    private func set(_ shortcut: Shortcut?) {
        var shortcuts = model.settings.shortcuts
        // Two actions can't share the same keys.
        if let shortcut {
            for (other, taken) in shortcuts where taken.keyCode == shortcut.keyCode && taken.modifiers == shortcut.modifiers { shortcuts[other] = nil }
        }
        shortcuts[action] = shortcut
        model.settings.shortcuts = shortcuts
    }

    private func stop() {
        guard isRecording else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
        model.shortcutsArePaused = false
    }
}

// MARK: - General

struct LoginSetting: View {
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        Toggle(isOn: Binding(get: { opensAtLogin }, set: set)) {
            Text("Open Inkwell when I log in")
            if let problem { Text(problem) }
        }
    }

    private func set(_ isOn: Bool) {
        do {
            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = nil
        } catch {
            problem = "macOS didn't allow that: \(error.localizedDescription) Moving Inkwell to your Applications folder usually fixes it."
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct DataSetting: View {
    let model: AppModel

    var body: some View {
        LabeledContent("Study log and diary") {
            HStack {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.log.fileURL]) }
                Menu("Export") {
                    Button("Study time as a spreadsheet…") { Exporter.exportCSV(from: model.log) }
                    Button("Diary as text…") { Exporter.exportDiary(model) }
                }
                .fixedSize()
            }
        }
    }
}

struct SettingsFileSetting: View {
    let settings: SettingsStore
    @State private var asksToReset = false
    @State private var problem: String?

    var body: some View {
        LabeledContent {
            HStack {
                Menu("Settings file") {
                    Button("Export…") { Exporter.exportSettings(settings) }
                    Button("Import…") { Exporter.importSettings(into: settings) { problem = $0 } }
                }
                .fixedSize()
                Button("Reset…") { asksToReset = true }
            }
        } label: {
            Text("Settings")
            if let problem { Text(problem) }
        }
        .confirmationDialog("Put every setting back to how it was at the start?", isPresented: $asksToReset) {
            Button("Reset settings", role: .destructive) { settings.startOver() }
        } message: {
            Text("Your study log, your diary and the looks you've saved stay as they are.")
        }
    }
}
