import InkwellCore
import SwiftUI

extension StatsRange {
    var name: String {
        switch self {
        case .week: return "7 days"
        case .month: return "30 days"
        case .quarter: return "12 weeks"
        case .year: return "12 months"
        }
    }
}

/// The Graph page: how much you've studied, and when.
public struct ProgressScreen: View {
    @ObservedObject private var model: AppModel
    @ObservedObject private var log: StudyLog
    private let settings: SettingsStore
    private let openTimer: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    @State private var emphasis: UUID?
    @State private var form: SessionForm.Purpose?
    @State private var deleting: StudySession?

    public init(model: AppModel, emphasis: UUID? = nil, openTimer: @escaping () -> Void = {}) {
        self.model = model
        self.openTimer = openTimer
        log = model.log
        settings = model.settings
        _emphasis = State(initialValue: emphasis)
    }

    public var body: some View {
        let theme = settings.theme(systemIsDark: colorScheme == .dark), range = settings.graphRange
        let statistics = model.statisticsSoFar
        let buckets = statistics.buckets(for: range)
        let color = colors(theme)
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let problem = log.problem { ProblemBanner(text: problem, theme: theme) }
                controls
                if log.sessions.isEmpty {
                    EmptyProgress(theme: theme, start: openTimer)
                } else {
                    Headline(model: model, statistics: statistics, buckets: buckets, range: range, emphasis: emphasis, theme: theme)
                    StudyChart(
                        buckets: buckets, range: range, calendar: model.statistics.calendar,
                        goal: settings.graphShowsGoal ? TimeInterval(settings.goalMinutes * 60) : 0, emphasis: emphasis, theme: theme,
                        color: color, subjectName: { log.name(of: $0) }
                    )
                    Columns(spacing: 44) {
                        SubjectBreakdown(totals: buckets.subjectTotals, name: { log.name(of: $0) }, color: color, theme: theme, emphasis: $emphasis)
                        SessionList(
                            sessions: sessions(in: buckets), calendar: model.statistics.calendar,
                            name: { log.name(of: $0) }, theme: theme,
                            edit: { form = .edit($0) }, delete: { deleting = $0 }
                        )
                        .id("\(range.rawValue) \(emphasis?.uuidString ?? "")")
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .sheet(item: $form) { SessionForm(purpose: $0, log: log, defaultSubject: model.engine.subjectID) }
        .confirmationDialog(
            "Delete this session?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { session in
            Button("Delete session", role: .destructive) { log.deleteSession(session.id) }
            Button("Keep it", role: .cancel) {}
        } message: { session in
            Text("\(TimeText.amount(session.seconds)) of \(log.name(of: session.subjectID)) will come off your graph. This can't be undone.")
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Picker("Time range", selection: settings.binding(\.graphRange)) {
                ForEach(StatsRange.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if let emphasis {
                Button("Show all subjects") { self.emphasis = nil }
                    .help("Stop picking out \(log.name(of: emphasis))")
            }
            Spacer()
            Button("Add time…") { form = .add }
                .help("Put in studying you did without the timer")
            Button("Export…") { Exporter.exportCSV(from: log) }
                .disabled(log.sessions.isEmpty)
                .help("Save every session as a spreadsheet")
        }
        .controlSize(.large)
    }

    /// Bars are in the ink you write with, or in a subject's own if it has one.
    private func colors(_ theme: InkTheme) -> (UUID) -> RGB {
        let inks = settings.subjectInks
        guard settings.graphUsesSubjectInks, !inks.isEmpty else { return { _ in theme.bar } }
        let own = inks.mapValues { theme.part(in: $0) }, rest = theme.part(in: settings.ink)
        return { own[$0.uuidString] ?? rest }
    }

    private func sessions(in buckets: [StudyBucket]) -> [StudySession] {
        guard let first = buckets.first?.start else { return [] }
        let calendar = model.statistics.calendar
        let from = calendar.start(of: first)
        return log.sessions.reversed().filter { $0.end > from && (emphasis == nil || $0.subjectID == emphasis) }
    }
}

// MARK: - Pieces

private struct Headline: View {
    let model: AppModel
    let statistics: Statistics
    let buckets: [StudyBucket]
    let range: StatsRange
    let emphasis: UUID?
    let theme: InkTheme

    var body: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 2) {
                Text(TimeText.amount(total)).font(.system(size: 50, weight: .bold))
                Text(caption).font(.system(size: 15)).foregroundStyle(theme.quiet.color)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            stat("Today", TimeText.amount(statistics.secondsToday), goalText)
            stat("Daily average", TimeText.amount(average), nil)
            stat("Days in a row", "\(statistics.streak(daysOff: model.settings.daysOff))", nil)
        }
    }

    private var total: TimeInterval {
        guard let emphasis else { return buckets.totalSeconds }
        return buckets.reduce(0) { $0 + ($1.secondsBySubject[emphasis] ?? 0) }
    }

    private var caption: String {
        let subject = emphasis.map { "on \(model.log.name(of: $0)) " } ?? ""
        return "studied \(subject)in the last \(range.name)"
    }

    private var goalText: String? {
        let goal = model.goalToday
        guard goal > 0 else { return nil }
        return statistics.secondsToday >= goal ? "Goal reached" : "of \(TimeText.amount(goal)) goal"
    }

    /// Counted from your first session if that falls inside the range, so a new log isn't
    /// watered down by days before you started.
    private var average: TimeInterval {
        let calendar = model.statistics.calendar
        guard let first = buckets.first?.start, let begun = model.log.sessions.first?.start else { return 0 }
        let from = max(first, calendar.day(containing: begun))
        let days = calendar.calendar.dateComponents([.day], from: from, to: model.statistics.today).day ?? 0
        return total / Double(max(1, days + 1))
    }

    private func stat(_ label: String, _ value: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 13)).foregroundStyle(theme.quiet.color)
            Text(value).font(.system(size: 22, weight: .semibold))
            if let detail { Text(detail).font(.system(size: 13)).foregroundStyle(theme.quiet.color) }
        }
        .padding(.top, 9)
        .accessibilityElement(children: .combine)
    }
}

private struct SubjectBreakdown: View {
    let totals: [(subjectID: UUID, seconds: TimeInterval)]
    let name: (UUID) -> String
    let color: (UUID) -> RGB
    let theme: InkTheme
    @Binding var emphasis: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Subjects").font(.system(size: 17, weight: .semibold))
            if totals.isEmpty {
                Text("Nothing in this range.").foregroundStyle(theme.quiet.color)
            }
            VStack(spacing: 2) {
                ForEach(totals, id: \.subjectID) { row($0.subjectID, $0.seconds) }
            }
        }
        .font(.system(size: 14))
    }

    private func row(_ id: UUID, _ seconds: TimeInterval) -> some View {
        let isPicked = emphasis == id
        let share = seconds / max(totals.first?.seconds ?? 1, 1)
        return Button {
            emphasis = isPicked ? nil : id
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(name(id)).fontWeight(isPicked ? .semibold : .regular).lineLimit(1)
                    Spacer(minLength: 12)
                    Text(TimeText.amount(seconds)).fontWeight(.semibold).monospacedDigit()
                }
                GeometryReader { geometry in
                    UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
                        .fill(emphasis == nil || isPicked ? color(id).color : theme.barMuted.color)
                        .frame(width: max(3, geometry.size.width * share))
                }
                .frame(height: 8)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .help(isPicked ? "Show all subjects" : "Pick out \(name(id)) in the graph")
    }
}

private struct SessionList: View {
    let sessions: [StudySession]
    let calendar: StudyCalendar
    let name: (UUID) -> String
    let theme: InkTheme
    let edit: (StudySession) -> Void
    let delete: (StudySession) -> Void

    @State private var limit = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sessions").font(.system(size: 17, weight: .semibold))
            if sessions.isEmpty {
                Text("Nothing in this range.").foregroundStyle(theme.quiet.color)
            }
            VStack(spacing: 0) {
                ForEach(days, id: \.day) { day in
                    HStack {
                        Text(title(day.day))
                        Spacer()
                        Text(TimeText.amount(day.sessions.reduce(0) { $0 + $1.seconds })).monospacedDigit().padding(.trailing, SessionRow.menuWidth)
                    }
                    .fontWeight(.semibold)
                    .padding(.top, day.day == days.first?.day ? 2 : 18)
                    .padding(.bottom, 6)
                    Rectangle().fill(theme.hairline.color).frame(height: 1).padding(.bottom, 3)
                    ForEach(day.sessions) { session in
                        SessionRow(session: session, subject: name(session.subjectID), theme: theme) { edit(session) } delete: { delete(session) }
                    }
                }
            }
            if sessions.count > limit {
                Button("Show older sessions") { limit += 30 }
            }
        }
        .font(.system(size: 14))
    }

    private var days: [(day: Date, sessions: [StudySession])] {
        let shown = sessions.prefix(limit)
        let grouped = Dictionary(grouping: shown) { calendar.day(containing: $0.start) }
        return grouped.keys.sorted(by: >).map { (day: $0, sessions: grouped[$0] ?? []) }
    }

    private func title(_ day: Date) -> String {
        let today = calendar.day(containing: Date())
        if day == today { return "Today" }
        if day == calendar.adding(-1, to: today) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(.forDates))
    }
}

private struct SessionRow: View {
    let session: StudySession
    let subject: String
    let theme: InkTheme
    let edit: () -> Void
    let delete: () -> Void
    @State private var isHovered = false

    static let menuWidth = 30.0
    /// Wide enough for the longest pair of times, so that everything lines up.
    private static let timesWidth = Locale.current.hourCycle.isTwelveHour ? 152.0 : 104.0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(time(session.start)) to \(time(session.end))")
                .monospacedDigit()
                .foregroundStyle(theme.quiet.color)
                .frame(width: Self.timesWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(session.aim ?? subject)
                    if let outcome = session.outcome {
                        Image(systemName: outcome.symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(theme.quiet.color).accessibilityLabel(outcome.name)
                    }
                }
                if session.aim != nil { Text(subject).font(.system(size: 12)).foregroundStyle(theme.quiet.color) }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(TimeText.amount(session.seconds)).monospacedDigit().fixedSize()
        }
        .padding(.trailing, Self.menuWidth)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .overlay(alignment: .trailing) {
            // Only where the pointer is. Thirty menus at once are slow to put on screen.
            if isHovered {
                Menu { choices } label: {
                    Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
        .background(.primary.opacity(isHovered ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous).inset(by: -1))
        .onHover { isHovered = $0 }
        .contextMenu { choices }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Edit", edit)
        .accessibilityAction(named: "Delete", delete)
    }

    @ViewBuilder private var choices: some View {
        Button("Edit…", action: edit)
        Button("Delete…", role: .destructive, action: delete)
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

private struct EmptyProgress: View {
    let theme: InkTheme
    let start: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your graph starts with your first session").font(.system(size: 28, weight: .bold))
            Text("Time a block of focus and it shows up here, even if you stop early. If you've already studied today, put it in by hand with Add time.")
                .font(.system(size: 15))
                .foregroundStyle(theme.quiet.color)
                .frame(maxWidth: 460, alignment: .leading)
            Button("Open the timer", action: start).controlSize(.large).buttonStyle(.borderedProminent)
        }
        .padding(.top, 70)
        .frame(maxWidth: .infinity, minHeight: 360, alignment: .topLeading)
    }
}

private struct ProblemBanner: View {
    let text: String
    let theme: InkTheme

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.system(size: 14, weight: .medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(theme.barMuted.color.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
