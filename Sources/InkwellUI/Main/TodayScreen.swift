import InkwellCore
import SwiftUI

/// The timer, what you're working on, and what you've done so far today.
struct TodayScreen: View {
    @ObservedObject private var model: AppModel
    @ObservedObject private var engine: TimerEngine
    @ObservedObject private var log: StudyLog
    private let settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme

    init(model: AppModel) {
        self.model = model
        engine = model.engine
        log = model.log
        settings = model.settings
    }

    var body: some View {
        let theme = settings.theme(systemIsDark: colorScheme == .dark, subject: engine.subjectID)
        HStack(alignment: .top, spacing: 48) {
            timer(theme).frame(width: 330)
            TodaysWork(model: model, log: log, theme: theme).frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: 1036)
        .padding(.horizontal, 32)
        .padding(.top, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func timer(_ theme: InkTheme) -> some View {
        let state = model.faceState
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 20) {
                Button { model.toggleTimer() } label: {
                    MiniWellView(
                        state: state, style: bigFace(theme), motion: .current(settings.values), stirredAt: model.disturbedAt
                    )
                    .frame(width: 148, height: 148)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(engine.status == .running ? "Pause" : "Start")
                .accessibilityValue(state.spokenTime)
                VStack(alignment: .leading, spacing: 4) {
                    Text(state.clock).font(settings.typeface.font(size: 38)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    Text(caption(state)).font(.system(size: 14)).foregroundStyle(theme.quiet.color)
                }
            }

            if let review = model.review {
                Plate(theme: theme) { ReviewQuestion(model: model, review: review, theme: theme) }
            }
            Plate(theme: theme) {
                VStack(alignment: .leading, spacing: 12) {
                    AimField(model: model, theme: theme, fontSize: 18, answersQuestions: false)
                    Rectangle().fill(theme.onPlate.color.opacity(0.14)).frame(height: 1)
                    HStack(spacing: 2) {
                        SubjectMenu(model: model, theme: theme, style: small(theme))
                        LengthMenu(model: model, theme: theme, style: small(theme), isShort: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, -6)
                }
            }
            HStack(spacing: 6) {
                Button(mainWord) { model.toggleTimer() }
                    .buttonStyle(PlateButtonStyle(theme: theme, isProminent: true, height: 38))
                if engine.phase.isBreak {
                    Button("Skip break") { model.takeOrSkipBreak() }.buttonStyle(secondary(theme))
                } else if engine.status != .ready, engine.plan.takesBreaks {
                    Button("Take a break") { model.takeOrSkipBreak() }.buttonStyle(secondary(theme))
                }
                if !engine.isIdle { Button("End") { model.endSession() }.buttonStyle(secondary(theme)).help("Stops the timer and saves the time so far") }
            }
        }
    }

    private func small(_ theme: InkTheme) -> PlateButtonStyle { PlateButtonStyle(theme: theme, height: 30, sidePadding: 6, fontSize: 14) }
    private func secondary(_ theme: InkTheme) -> PlateButtonStyle { PlateButtonStyle(theme: theme, isSelected: true, height: 38, sidePadding: 14, fontSize: 15) }

    /// The mini timer's own look, at a size where the ink says enough by itself.
    private func bigFace(_ theme: InkTheme) -> FaceStyle {
        var preferences = settings.values
        if preferences.miniShows != .inkOnly { preferences.miniShows = .minutes }
        return FaceStyle(theme: theme, preferences: preferences)
    }

    private var mainWord: String {
        switch engine.status {
        case .ready: return engine.phase.isBreak ? "Start break" : "Start"
        case .running: return "Pause"
        case .paused: return "Resume"
        }
    }

    private func caption(_ state: FaceState) -> String {
        switch engine.status {
        case .ready: return engine.phase.isBreak ? state.title : "ready when you are"
        case .paused: return "paused"
        case .running: return state.isOvertime ? "over time" : (engine.phase.isBreak ? "of your break" : "") + (state.countsUp ? "so far" : engine.phase.isBreak ? " left" : "left")
        }
    }
}

/// Today's entries, just as they'll read in the diary.
private struct TodaysWork: View {
    @ObservedObject var model: AppModel
    @ObservedObject var log: StudyLog
    let theme: InkTheme

    var body: some View {
        let calendar = model.statistics.calendar, today = model.statistics.today
        let sessions = model.sessionsSoFar.reversed().prefix { calendar.day(containing: $0.start) >= today }.reversed()
        let entries = DiaryPages.entries(Array(sessions))
        let open = log.openAims(since: calendar.adding(-21, to: today), limit: 8).filter { $0.aim != model.settings.aim }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(TimeText.amount(model.secondsToday)).font(.system(size: 34, weight: .bold))
                    Text(goalText).font(.system(size: 15)).foregroundStyle(theme.quiet.color)
                    Spacer()
                }
                if model.goalToday > 0 { GoalBar(share: model.secondsToday / model.goalToday, theme: theme) }
            }
            if entries.isEmpty, open.isEmpty {
                Text("Nothing in the diary for today yet. Say what you're working on, press Start, and it goes in here.")
                    .font(.system(size: 15))
                    .lineSpacing(3)
                    .foregroundStyle(theme.quiet.color)
                    .frame(maxWidth: 380, alignment: .leading)
                    .padding(.top, 10)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(entries.reversed()) { entry in
                            EntryRow(entry: entry, subject: log.name(of: entry.subjectID), isNow: entry.sessionIDs.last == model.inProgress?.id, theme: theme) { outcome in
                                if let last = entry.sessionIDs.last { log.setOutcome(outcome, of: last) }
                            }
                        }
                        if !open.isEmpty { StillOpen(model: model, sessions: open, theme: theme).padding(.top, entries.isEmpty ? 6 : 28) }
                    }
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.never)
            }
        }
    }

    private var goalText: String {
        if model.goalToday <= 0 { return "studied today" }
        return model.secondsToday >= model.goalToday ? "today, goal reached" : "of \(TimeText.amount(model.goalToday)) today"
    }
}

/// What you set out to do and haven't finished, until you pick it up again or tick it off.
private struct StillOpen: View {
    let model: AppModel
    let sessions: [StudySession]
    let theme: InkTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Still open").font(.system(size: 17, weight: .semibold)).padding(.bottom, 4)
            ForEach(sessions) { session in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Button { model.log.setOutcome(.done, of: session.id) } label: {
                        Image(systemName: "circle").font(.system(size: 15, weight: .medium)).frame(width: 22, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Mark it done")
                    .accessibilityLabel("Mark it done")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.aim ?? "").fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                        Text("\(model.log.name(of: session.subjectID)), \(session.start.formatted(.relative(presentation: .named)))")
                            .font(.system(size: 13))
                            .foregroundStyle(theme.quiet.color)
                    }
                    Spacer(minLength: 8)
                    Button("Pick up") { model.workAgain(on: session.aim, subject: session.subjectID) }
                        .buttonStyle(PlateButtonStyle(theme: theme, isSelected: true, height: 28, sidePadding: 11, fontSize: 13))
                        .help("Work on this next")
                }
                .font(.system(size: 15))
                .padding(.vertical, 9)
                .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline.color).frame(height: 1) }
            }
        }
    }
}

private struct GoalBar: View {
    let share: Double
    let theme: InkTheme

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.barMuted.color.opacity(0.6))
                Capsule().fill(theme.bar.color).frame(width: max(share > 0 ? 8 : 0, geometry.size.width * min(1, share)))
            }
        }
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityLabel("Daily goal")
        .accessibilityValue("\(Int(min(1, share) * 100)) percent")
    }
}

private struct EntryRow: View {
    let entry: DiaryEntry
    let subject: String
    /// It's what the timer is on, so there's nothing to say about it yet.
    let isNow: Bool
    let theme: InkTheme
    let report: (Outcome?) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(entry.start.formatted(date: .omitted, time: .shortened))
                .monospacedDigit()
                .foregroundStyle(theme.quiet.color)
                .frame(width: 62, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.aim ?? subject).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                if entry.aim != nil { Text(subject).font(.system(size: 13)).foregroundStyle(theme.quiet.color) }
            }
            Spacer(minLength: 8)
            if isNow {
                Text("now").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.quiet.color)
            } else if entry.aim != nil {
                OutcomeMenu(outcome: entry.outcome, theme: theme, report: report)
            }
            Text(TimeText.amount(entry.seconds)).monospacedDigit().frame(width: 62, alignment: .trailing)
        }
        .font(.system(size: 15))
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline.color).frame(height: 1) }
    }
}

/// How it went. Click to change your mind.
struct OutcomeMenu: View {
    let outcome: Outcome?
    let theme: InkTheme
    let report: (Outcome?) -> Void

    var body: some View {
        Menu {
            ForEach(Outcome.allCases, id: \.self) { choice in
                Button { report(choice) } label: { Label(choice.name, systemImage: choice.symbol) }
            }
            if outcome != nil {
                Divider()
                Button("Clear") { report(nil) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: outcome?.symbol ?? "circle.dashed").font(.system(size: 12, weight: .bold))
                Text(outcome?.name ?? "How did it go?").font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(outcome == nil ? theme.quiet.color : theme.onPaper.color)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
