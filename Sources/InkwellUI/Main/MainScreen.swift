import InkwellCore
import SwiftUI

/// The pages of the Inkwell window.
public enum MainTab: String, Choice {
    case today, diary, graph, friends

    public var name: String {
        switch self {
        case .today: return "Today"
        case .diary: return "Diary"
        case .graph: return "Graph"
        case .friends: return "Friends"
        }
    }
}

/// Which page the window is open at.
@MainActor
final class MainPlace: ObservableObject {
    @Published var tab = MainTab.today
}

/// The Inkwell window: a few pages with index tabs along the top.
struct MainScreen: View {
    let model: AppModel
    @ObservedObject var place: MainPlace
    @Environment(\.colorScheme) private var colorScheme

    static let tabHeight = 34.0
    /// Room for the window's own buttons, which sit in the same strip as the tabs.
    static let stripHeight = 42.0

    var body: some View {
        let theme = model.settings.theme(systemIsDark: colorScheme == .dark)
        VStack(spacing: 0) {
            strip(theme)
            Room {
                switch place.tab {
                case .today: TodayScreen(model: model)
                case .diary: DiaryScreen(model: model)
                case .graph: ProgressScreen(model: model) { place.tab = .today }
                case .friends: FriendsScreen(theme: theme)
                }
            }
        }
        .foregroundStyle(theme.onPaper.color)
        .tint(theme.bar.color)
        .background(theme.paper.color)
        .ignoresSafeArea()
        .onAppear { model.refreshDay() }
    }

    private func strip(_ theme: InkTheme) -> some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(MainTab.allCases.enumerated()), id: \.element) { index, tab in
                IndexTab(tab: tab, isOpen: place.tab == tab, theme: theme) { place.tab = tab }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            Spacer()
            Button { model.openSettings(nil) } label: {
                Image(systemName: "gearshape").font(.system(size: 15, weight: .medium)).frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 5)
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")
        }
        .padding(.leading, 88)
        .padding(.trailing, 14)
        .frame(height: Self.stripHeight, alignment: .bottom)
        .background(theme.desk.color)
    }
}

/// A tab like the ones down the side of an address book. The open one is part of the page.
private struct IndexTab: View {
    let tab: MainTab
    let isOpen: Bool
    let theme: InkTheme
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            Text(tab.name)
                .font(.system(size: 14, weight: isOpen ? .semibold : .medium))
                .foregroundStyle(isOpen ? theme.onPaper.color : theme.quiet.color)
                .padding(.horizontal, 18)
                .frame(height: isOpen ? MainScreen.tabHeight : MainScreen.tabHeight - 4)
                .background(
                    (isOpen ? theme.paper.color : theme.barMuted.color.opacity(isHovered ? 0.55 : 0.32)),
                    in: UnevenRoundedRectangle(topLeadingRadius: 9, topTrailingRadius: 9, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isOpen ? [.isSelected] : [])
    }
}

/// Holds the place for something that isn't there yet, and says so.
struct FriendsScreen: View {
    let theme: InkTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: -14) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .strokeBorder(theme.bar.color.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                        .background(Circle().fill(theme.paper.color))
                        .frame(width: 52, height: 52)
                        .zIndex(Double(3 - index))
                }
            }
            .accessibilityHidden(true)
            Text("Friends aren't here yet").font(.system(size: 28, weight: .bold))
            Text("This page is saved for them. The plan is to see how long your friends have studied and what they're working on, and to keep each other to it. For now, nothing you do in Inkwell leaves this Mac.")
                .font(.system(size: 15))
                .lineSpacing(3)
                .foregroundStyle(theme.quiet.color)
                .frame(maxWidth: 470, alignment: .leading)
        }
        .frame(maxWidth: 1036, maxHeight: .infinity, alignment: .topLeading)
        .padding(.top, 76)
        .padding(.horizontal, 32)
    }
}
