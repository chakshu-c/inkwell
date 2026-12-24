import InkwellCore
import SwiftUI

/// Shows what you're changing, above the settings that change it.
struct SettingsPreview: View {
    let page: SettingsPage
    let model: AppModel

    var body: some View {
        switch page {
        case .mini: MiniPreview(settings: model.settings).modifier(Framed(height: 178))
        case .screen: ScreenPreview(settings: model.settings).modifier(Framed(height: 210))
        case .look: LookPreview(settings: model.settings).modifier(Framed(height: 150))
        case .diary: DiaryPreview(settings: model.settings).modifier(Framed(height: 196))
        default: EmptyView()
        }
    }
}

private struct Framed: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity).frame(height: height).padding(.horizontal, 20).padding(.bottom, 4).accessibilityElement(children: .ignore).accessibilityLabel("Preview")
    }
}

extension FaceState {
    /// Something to look at in the previews.
    static let sample: FaceState = {
        var state = FaceState()
        state.status = .running
        state.displaySeconds = 14 * 60 + 12
        state.inkLevel = Double(14 * 60 + 12) / 1500
        state.title = "Linear algebra"
        state.aim = "Problem set 7, questions 3 to 6"
        state.note = "1h 40m of 2h today"
        state.blocksDone = 1
        return state
    }()

    static let sampleBreak: FaceState = {
        var state = sample
        state.phase = .shortBreak
        state.displaySeconds = 3 * 60 + 5
        state.scaleSeconds = 300
        state.inkLevel = 185.0 / 300
        state.title = "Short break"
        return state
    }()

    /// The same moment the way these settings would tell it.
    func told(by preferences: Preferences) -> FaceState {
        var state = self
        state.drains = !preferences.fillsUp
        if preferences.fillsUp { state.inkLevel = 1 - inkLevel }
        if preferences.showsTimeSoFar, !phase.isBreak {
            state.countsUp = true
            state.displaySeconds = Int(scaleSeconds) - displaySeconds
        }
        return state
    }
}

/// A corner of a screen with the timer in it, at its real size.
private struct MiniPreview: View {
    let settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let values = settings.values, corner = values.miniPlace.corner
        let size = MiniShape.size(values)
        let theme = settings.theme(systemIsDark: colorScheme == .dark)
        let shape = MiniShape(size: size, preferences: values)
        MiniWellView(state: FaceState.sample.told(by: values), style: FaceStyle(theme: theme, preferences: values))
            .frame(width: size.width, height: size.height)
            .background {
                if values.miniHasShadow {
                    RoundedRectangle(cornerRadius: shape.radius, style: shape.isRound ? .circular : .continuous)
                        .fill(theme.paper.color)
                        .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
                }
            }
            .opacity(values.miniOpacity)
            .padding(MiniPlace.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment(horizontal: corner.isLeft ? .leading : .trailing, vertical: corner.isBottom ? .bottom : .top))
            .background(.primary.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct ScreenPreview: View {
    let settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let values = settings.values
        Screen(state: .sample, values: values, theme: settings.theme(systemIsDark: colorScheme == .dark)).opacity(values.coverStrength)
    }
}

private struct LookPreview: View {
    let settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let values = settings.values, theme = settings.theme(systemIsDark: colorScheme == .dark)
        HStack(spacing: 14) {
            Screen(state: .sample, values: values, theme: theme)
            Screen(state: .sampleBreak, values: values, theme: theme)
        }
    }
}

private struct Screen: View {
    let state: FaceState
    let values: Preferences
    let theme: InkTheme

    var body: some View {
        CoverWellView(state: state.told(by: values), style: FaceStyle(theme: theme, preferences: values))
            .aspectRatio(1.56, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.primary.opacity(0.14)))
    }
}

/// The top of a page, at its real size.
private struct DiaryPreview: View {
    let settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme

    private static let subjects = (UUID(), UUID())
    private static let page: BookPage = {
        let day = Calendar.current.startOfDay(for: Date())
        func entry(_ subject: UUID, _ aim: String, _ outcome: Outcome, _ hour: Double, _ minutes: Double) -> DiaryEntry {
            let start = day.addingTimeInterval(hour * 3600)
            return DiaryEntry(subjectID: subject, aim: aim, outcome: outcome, start: start, end: start.addingTimeInterval(minutes * 60), seconds: minutes * 60, sessionIDs: [UUID()])
        }
        let entries = [entry(subjects.0, "Problem set 7, questions 3 to 6", .done, 9.25, 50), entry(subjects.1, "Write up the titration", .partly, 14, 75)]
        return .day(DiaryDay(day: day, entries: entries, stretches: entries.map { Segment(start: $0.start, seconds: $0.seconds) }))
    }()

    var body: some View {
        let style = DiaryStyle(settings: settings, theme: settings.theme(systemIsDark: colorScheme == .dark), today: Calendar.current.startOfDay(for: Date()), calendar: .current)
        var actions = DiaryActions()
        actions.subjectName = { $0 == Self.subjects.0 ? "Linear algebra" : "Chemistry" }
        return BookPageView(page: Self.page, isLeft: false, style: style, actions: actions)
            .frame(width: 458, height: 560)
            .padding([.top, .trailing], 9)
            .background(style.cover.color, in: UnevenRoundedRectangle(topTrailingRadius: 8))
            .frame(height: 196, alignment: .top)
            .clipped()
            .allowsHitTesting(false)
    }
}
