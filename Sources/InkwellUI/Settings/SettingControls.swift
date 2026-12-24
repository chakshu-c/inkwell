import SwiftUI

// The ordinary lines in Settings. Each reads one setting by its path.

struct ToggleSetting: View {
    let settings: SettingsStore
    let title: String
    let path: WritableKeyPath<Preferences, Bool>
    var hint = ""

    var body: some View {
        Toggle(isOn: settings.binding(path)) {
            Text(title)
            if !hint.isEmpty { Text(hint) }
        }
    }
}

struct ChoiceSetting<Value: Choice>: View {
    let settings: SettingsStore
    let title: String
    let path: WritableKeyPath<Preferences, Value>
    var choices: [Value] = Array(Value.allCases)
    var isSegmented = false

    var body: some View {
        let picker = Picker(title, selection: settings.binding(path)) {
            ForEach(choices) { Text($0.name).tag($0) }
        }
        if isSegmented { picker.pickerStyle(.segmented) } else { picker }
    }
}

struct SliderSetting: View {
    let settings: SettingsStore
    let title: String
    let path: WritableKeyPath<Preferences, Double>
    let range: ClosedRange<Double>
    var low = ""
    var high = ""
    /// Snaps to the starting value when close to it.
    var home: Double?
    var describe: ((Double) -> String)?

    var body: some View {
        let value = settings.binding(path)
        let snapping = Binding(get: { value.wrappedValue }, set: { new in
            let isHome = home.map { abs(new - $0) < (range.upperBound - range.lowerBound) * 0.02 } ?? false
            value.wrappedValue = isHome ? home! : new
        })
        Slider(value: snapping, in: range) {
            Text(title)
            if let describe { Text(describe(value.wrappedValue)) }
        } minimumValueLabel: { Text(low) } maximumValueLabel: { Text(high) }
    }
}

struct NumberSetting: View {
    let settings: SettingsStore
    let title: String
    let path: WritableKeyPath<Preferences, Int>
    let range: ClosedRange<Int>
    var unit = "min"

    var body: some View {
        LabeledContent(title) { MinutesField(title, minutes: settings.binding(path), range: range, unit: unit) }
    }
}

/// A length kept in seconds and typed in minutes.
struct MinutesSetting: View {
    let settings: SettingsStore
    let title: String
    let path: WritableKeyPath<Preferences, TimeInterval>
    let range: ClosedRange<Int>

    var body: some View {
        let seconds = settings.binding(path)
        let minutes = Binding(get: { max(range.lowerBound, Int((seconds.wrappedValue / 60).rounded())) }, set: { seconds.wrappedValue = TimeInterval($0 * 60) })
        LabeledContent(title) { MinutesField(title, minutes: minutes, range: range) }
    }
}

/// A short list of particular values with names, such as "Never" and "5 min before".
struct ListSetting<Value: Hashable>: View {
    let settings: SettingsStore
    let title: String
    let path: WritableKeyPath<Preferences, Value>
    let choices: [(Value, String)]

    var body: some View {
        Picker(title, selection: settings.binding(path)) {
            ForEach(choices, id: \.0) { Text($0.1).tag($0.0) }
        }
    }
}

struct TextSetting: View {
    let settings: SettingsStore
    let title: String
    let path: WritableKeyPath<Preferences, String>
    /// Goes back to this when it's left empty.
    let fallback: String
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(title, text: $text, prompt: Text(fallback))
            .focused($isFocused)
            .onSubmit(save)
            .onChange(of: isFocused) { if !isFocused { save() } }
            .onAppear { text = settings[dynamicMember: path] }
    }

    private func save() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        settings[dynamicMember: path] = words.isEmpty ? fallback : words
        text = settings[dynamicMember: path]
    }
}

struct SoundSetting: View {
    let settings: SettingsStore
    let title: String
    let path: WritableKeyPath<Preferences, String>

    var body: some View {
        let name = settings.binding(path)
        Picker(title, selection: Binding(get: { name.wrappedValue }, set: { chosen in
            name.wrappedValue = chosen
            Sounds.play(chosen, volume: settings.volume)
        })) {
            Text("None").tag(Sounds.none)
            Divider()
            ForEach(Sounds.names, id: \.self) { Text($0).tag($0) }
        }
    }
}

struct VolumeSetting: View {
    let settings: SettingsStore

    var body: some View {
        Slider(value: settings.binding(\.volume), in: 0...1) { Text("Volume") } minimumValueLabel: {
            Image(systemName: "speaker.fill")
        } maximumValueLabel: {
            Image(systemName: "speaker.wave.3.fill")
        } onEditingChanged: { isDragging in
            if !isDragging { Sounds.play(settings.focusEndSound, volume: settings.volume) }
        }
    }
}

/// Several switches that belong together, as checkboxes in two columns.
struct ChecklistSetting<Value: Choice>: View {
    let settings: SettingsStore
    let title: String
    let path: WritableKeyPath<Preferences, Set<Value>>

    var body: some View {
        let chosen = settings.binding(path)
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 7) {
                ForEach(Array(Value.allCases)) { value in
                    Toggle(value.name, isOn: Binding(
                        get: { chosen.wrappedValue.contains(value) },
                        set: { if $0 { chosen.wrappedValue.insert(value) } else { chosen.wrappedValue.remove(value) } }
                    ))
                    .toggleStyle(.checkbox)
                }
            }
        }
        .padding(.vertical, 3)
    }
}
