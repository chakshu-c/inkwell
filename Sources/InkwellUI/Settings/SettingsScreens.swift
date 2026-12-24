import SwiftUI

public enum SettingsPage: String, Choice {
    case timer, aim, mini, screen, look, diary, graph, subjects, sounds, shortcuts, general

    public var name: String {
        switch self {
        case .timer: return "Timer"
        case .aim: return "What I'm working on"
        case .mini: return "Mini timer"
        case .screen: return "Full screen"
        case .look: return "Look"
        case .diary: return "Diary"
        case .graph: return "Graph"
        case .subjects: return "Subjects"
        case .sounds: return "Sounds"
        case .shortcuts: return "Shortcuts"
        case .general: return "General"
        }
    }

    var symbol: String {
        switch self {
        case .timer: return "timer"
        case .aim: return "pencil.line"
        case .mini: return "pip"
        case .screen: return "macwindow"
        case .look: return "drop"
        case .diary: return "book.closed"
        case .graph: return "chart.bar"
        case .subjects: return "books.vertical"
        case .sounds: return "speaker.wave.2"
        case .shortcuts: return "command"
        case .general: return "gearshape"
        }
    }
}

/// Which page Settings is open at.
@MainActor
final class SettingsPlace: ObservableObject {
    @Published var page = SettingsPage.timer
    @Published var search = ""
}

/// One line in Settings.
struct SettingRow: Identifiable {
    let title: String
    /// Other words someone might look for it by.
    var words = ""
    /// Leaves out what makes no difference right now.
    var isShown: @MainActor (SettingsStore) -> Bool = { _ in true }
    /// Puts it back to how it was at the start.
    var reset: (inout Preferences) -> Void = { _ in }
    let content: AnyView

    var id: String { title }

    func matches(_ search: String) -> Bool {
        let text = title + " " + words
        return search.split(separator: " ").allSatisfy { text.localizedStandardContains($0) }
    }
}

struct SettingSection: Identifiable {
    /// Empty when it's all there is on the page.
    var title = ""
    var note = ""
    let rows: [SettingRow]

    var id: String { title }
}

/// The Settings window: pages down the side, and a search across all of them.
struct SettingsScreen: View {
    let model: AppModel
    @ObservedObject var place: SettingsPlace

    var body: some View {
        let catalogue = SettingsCatalogue(model: model)
        HStack(spacing: 0) {
            sidebar
            Divider()
            Room {
                VStack(spacing: 0) {
                    Text(isSearching ? "Results" : place.page.name)
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24)
                        .frame(height: 52)
                    if isSearching {
                        SettingsForm(settings: model.settings, sections: catalogue.results(for: place.search)).id("search")
                    } else {
                        SettingsPreview(page: place.page, model: model)
                        SettingsForm(settings: model.settings, sections: catalogue.sections(on: place.page), canReset: true).id(place.page)
                    }
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea()
    }

    private var isSearching: Bool { !place.search.trimmingCharacters(in: .whitespaces).isEmpty }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search settings", text: $place.search, prompt: Text("Search"))
                    .textFieldStyle(.plain)
                    .labelsHidden()
                    .onExitCommand { place.search = "" }
                if isSearching {
                    Button { place.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear the search")
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.bottom, 10)
            ForEach(SettingsPage.allCases) { page in
                PageButton(page: page, isOpen: place.page == page && !isSearching) {
                    place.search = ""
                    place.page = page
                }
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.top, 52)
        .frame(width: 218)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.35))
    }
}

private struct PageButton: View {
    let page: SettingsPage
    let isOpen: Bool
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                Image(systemName: page.symbol).font(.system(size: 13, weight: .medium)).frame(width: 20)
                Text(page.name).font(.system(size: 13, weight: isOpen ? .semibold : .regular))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(.primary.opacity(isOpen ? 0.12 : isHovered ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

/// The lines of one page. Each follows only the setting it changes, so dragging a slider
/// redraws that line and nothing else.
private struct SettingsForm: View {
    let settings: SettingsStore
    let sections: [SettingSection]
    var canReset = false

    var body: some View {
        if sections.isEmpty {
            Text("Nothing in Settings matches that.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Form {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.rows) { ShownRow(settings: settings, row: $0) }
                    } header: {
                        if !section.title.isEmpty { Text(section.title) }
                    } footer: {
                        if !section.note.isEmpty {
                            Text(section.note).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                if canReset { ResetPage(settings: settings, rows: sections.flatMap(\.rows)) }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
    }
}

/// Puts one page back to how it was, once there's something on it that has changed.
private struct ResetPage: View {
    let settings: SettingsStore
    let rows: [SettingRow]

    var body: some View {
        let isChanged = reset(settings.values) != settings.values
        Section {} footer: {
            Button("Reset this page") { settings.change { $0 = reset($0) } }
                .disabled(!isChanged)
                .opacity(isChanged ? 1 : 0)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func reset(_ preferences: Preferences) -> Preferences { rows.reduce(into: preferences) { $1.reset(&$0) } }
}

private struct ShownRow: View {
    let settings: SettingsStore
    let row: SettingRow

    var body: some View {
        if row.isShown(settings) { row.content }
    }
}
