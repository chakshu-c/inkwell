import AppKit
import SwiftUI

/// The fonts on this Mac that can write numbers.
@MainActor
final class FontList: ObservableObject {
    static let shared = FontList()
    @Published private(set) var families: [String] = []

    private init() {
        // Opening a few hundred fonts takes a moment, so it happens out of the way.
        let names = NSFontManager.shared.availableFontFamilies
        Task {
            families = await Task.detached(priority: .userInitiated) { names.filter(Self.canWriteNumbers) }.value
        }
    }

    private nonisolated static func canWriteNumbers(_ family: String) -> Bool {
        let descriptor = NSFontDescriptor(fontAttributes: [.family: family])
        guard let font = NSFont(descriptor: descriptor, size: 12), !font.fontDescriptor.symbolicTraits.contains(.classSymbolic) else { return false }
        return CharacterSet(charactersIn: "0123456789").isSubset(of: font.coveredCharacterSet)
    }
}

/// Any font on the Mac, with arrows to leaf through them while you watch the preview.
private struct FontMenu: View {
    let title: String
    @Binding var family: String
    /// What it says when the font in use isn't one from the menu.
    let otherwise: String
    @ObservedObject private var fonts = FontList.shared

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Picker(title, selection: $family) {
                    if !fonts.families.contains(family) { Text(otherwise).tag(family) }
                    ForEach(fonts.families, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Stepper(title) { step(1) } onDecrement: { step(-1) }
                    .labelsHidden()
                    .help("Go through them one by one")
            }
        }
    }

    private func step(_ count: Int) {
        guard !fonts.families.isEmpty else { return }
        let next = (fonts.families.firstIndex(of: family) ?? (count > 0 ? -1 : 0)) + count
        family = fonts.families[(next + fonts.families.count) % fonts.families.count]
    }
}

private struct SampleGrid<Sample: View>: View {
    let choices: [(value: String, name: String)]
    @Binding var chosen: String
    @ViewBuilder let sample: (String) -> Sample

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(choices, id: \.value) { choice in
                let isChosen = choice.value == chosen
                Button { chosen = choice.value } label: {
                    VStack(spacing: 5) {
                        sample(choice.value).frame(height: 28)
                        Text(choice.name).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(.primary.opacity(isChosen ? 0.1 : 0.03), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(isChosen ? Color.primary : .clear, lineWidth: 1.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(choice.name)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }
}

struct TypefaceSetting: View {
    let settings: SettingsStore

    var body: some View {
        let typeface = settings.binding(\.typeface)
        let name = Binding(get: { typeface.wrappedValue.rawValue }, set: { typeface.wrappedValue = Typeface(rawValue: $0) })
        VStack(spacing: 12) {
            SampleGrid(choices: Typeface.picks.map { ($0.rawValue, $0.name) }, chosen: name) {
                NumeralShape("25", typeface: Typeface(rawValue: $0)).fill(.primary)
            }
            FontMenu(title: "Or any font on this Mac", family: name, otherwise: "One of the above")
        }
        .padding(.vertical, 4)
    }
}

struct HandSetting: View {
    let settings: SettingsStore

    /// The more legible hands that come with macOS.
    private static let hands: [(value: String, name: String)] = {
        let there = Set(NSFontManager.shared.availableFontFamilies)
        return [
            ("Bradley Hand", "Bradley Hand"), ("Noteworthy", "Noteworthy"), ("Chalkboard SE", "Chalkboard"), ("Marker Felt", "Marker"),
            ("Snell Roundhand", "Roundhand"), ("Apple Chancery", "Chancery"), ("Savoye LET", "Savoye"), ("American Typewriter", "Typewriter"), ("Helvetica Neue", "Plain"),
        ].filter { there.contains($0.0) }.map { (value: $0.0, name: $0.1) }
    }()

    var body: some View {
        let hand = settings.binding(\.diaryHand)
        VStack(spacing: 12) {
            SampleGrid(choices: Self.hands, chosen: hand) { Text("Read chapter 5").font(.custom($0, size: 17)).lineLimit(1).minimumScaleFactor(0.7) }
            FontMenu(title: "Or any font on this Mac", family: hand, otherwise: hand.wrappedValue)
        }
        .padding(.vertical, 4)
    }
}
