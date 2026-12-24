import SwiftUI

/// The bottles in a row, with a well at the end for any colour you like.
struct InkSwatches: View {
    @Binding var choice: Ink?
    /// What leaving it to the app is called. Empty when something has to be chosen.
    var unset = ""
    var unsetColor = Color.clear

    var body: some View {
        HStack(spacing: 5) {
            if !unset.isEmpty {
                Swatch(name: unset, color: unsetColor, isChosen: choice == nil, symbol: "arrow.uturn.backward") { choice = nil }
            }
            ForEach(Ink.bottles) { ink in
                Swatch(name: ink.name, color: ink.recipe.rgb.color, isChosen: choice == ink) { choice = ink }
            }
            ColorPicker("Any other colour", selection: Binding(
                get: { choice.map { $0.isYourOwn ? $0.picked.color : $0.recipe.rgb.color } ?? unsetColor },
                set: { choice = Ink(RGB($0)) }
            ), supportsOpacity: false)
            .labelsHidden()
            .help("Any other colour")
            .padding(2)
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(choice?.isYourOwn == true ? Color.primary : .clear, lineWidth: 2))
        }
    }
}

private struct Swatch: View {
    let name: String
    let color: Color
    let isChosen: Bool
    var symbol = ""
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Circle()
                .fill(color)
                .overlay(Circle().strokeBorder(.primary.opacity(0.18)))
                .overlay { if !symbol.isEmpty { Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(.primary) } }
                .frame(width: 18, height: 18)
                .padding(3)
                .overlay(Circle().strokeBorder(isChosen ? Color.primary : .clear, lineWidth: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

struct InkSetting: View {
    let settings: SettingsStore
    let title: String
    let path: WritableKeyPath<Preferences, Ink>

    var body: some View {
        let ink = settings.binding(path)
        LabeledContent {
            InkSwatches(choice: Binding(get: { ink.wrappedValue }, set: { if let new = $0 { ink.wrappedValue = new } }))
        } label: {
            Text(title)
            Text(ink.wrappedValue.name)
        }
    }
}

struct BreakInkSetting: View {
    let settings: SettingsStore

    var body: some View {
        LabeledContent {
            InkSwatches(choice: settings.binding(\.breakInk), unset: "The same ink, watered down", unsetColor: InkTheme(ink: settings.ink).wash.color)
        } label: {
            Text("Breaks")
            Text(settings.breakInk?.name ?? "Watered down")
        }
    }
}

struct PaperSetting: View {
    let settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let paper = settings.binding(\.paper)
        LabeledContent {
            HStack(spacing: 5) {
                ForEach(Paper.shelf, id: \.paper) { choice in
                    let theme = InkTheme(ink: settings.ink, paper: choice.paper, systemIsDark: colorScheme == .dark)
                    Swatch(name: choice.name, color: theme.paper.color, isChosen: paper.wrappedValue == choice.paper, symbol: choice.paper == .matchSystem ? "circle.lefthalf.filled" : "") {
                        paper.wrappedValue = choice.paper
                    }
                }
                ColorPicker("Any other colour", selection: Binding(
                    get: { settings.theme(systemIsDark: colorScheme == .dark).paper.color },
                    set: { paper.wrappedValue = Paper(RGB($0)) }
                ), supportsOpacity: false)
                .labelsHidden()
                .help("Any other colour")
                .padding(2)
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(paper.wrappedValue.isYourOwn ? Color.primary : .clear, lineWidth: 2))
            }
        } label: {
            Text("Paper")
            Text(paper.wrappedValue.name)
        }
    }
}

// MARK: - Looks

/// Whole looks to pick from, each drawn as the timer it would give you.
struct LookShelf: View {
    let settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var name = ""

    var body: some View {
        let current = Look(named: "", from: settings.values), saved = settings.savedLooks
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 6)], spacing: 10) {
                ForEach(Look.ready) { tile($0, current) }
                ForEach(saved, id: \.savedID) { look in
                    tile(look, current).contextMenu { Button("Remove “\(look.name)”") { remove(look) } }
                }
            }
            HStack {
                Button("Surprise me") { settings.change { Look.random().apply(to: &$0) } }
                    .help("Mixes an ink, a paper and a typeface at random")
                Spacer()
                TextField("Name for this look", text: $name, prompt: Text("Name this look"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                    .onSubmit(save)
                Button("Save look", action: save).disabled(trimmedName.isEmpty)
            }
            if !saved.isEmpty { Text("Right-click one of yours to remove it.").font(.callout).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
    }

    private func tile(_ look: Look, _ current: Look) -> some View {
        let isChosen = look.isSame(as: current)
        let preferences = look.applied(to: Preferences())
        return Button { settings.change { look.apply(to: &$0) } } label: {
            VStack(spacing: 6) {
                MiniWellView(
                    state: .sample,
                    style: FaceStyle(theme: InkTheme(ink: look.ink, breakInk: look.breakInk, paper: look.paper, systemIsDark: colorScheme == .dark), preferences: preferences)
                )
                .frame(width: 52, height: 52)
                Text(look.name).font(.system(size: 11)).lineLimit(1)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(.primary.opacity(isChosen ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(look.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        let look = Look(named: trimmedName, from: settings.values)
        // Saving under a name you've used before replaces that one.
        if let index = settings.savedLooks.firstIndex(where: { $0.name == look.name }) {
            settings.savedLooks[index] = look
        } else {
            settings.savedLooks.append(look)
        }
        name = ""
    }

    private func remove(_ look: Look) { settings.savedLooks.removeAll { $0.name == look.name } }
}

private extension Look {
    /// A look of yours may share its name with one of the ready ones.
    var savedID: String { "saved " + name }

    func applied(to preferences: Preferences) -> Preferences {
        var preferences = preferences
        apply(to: &preferences)
        return preferences
    }

    static func random() -> Look {
        Look(
            name: "", ink: Ink.bottles.randomElement() ?? .royalBlue, breakInk: Bool.random() ? Ink.bottles.randomElement() : nil,
            paper: Paper.shelf.randomElement()?.paper ?? .light, typeface: (Typeface.picks + Typeface.quirky).randomElement() ?? .clarendon,
            miniFill: [.well, .well, .ring].randomElement() ?? .well, miniRoundness: [0, 0.12, 0.27, 0.27, 0.5].randomElement() ?? 0.27,
            miniRim: [0.6, 1, 1.6].randomElement() ?? 1
        )
    }
}
