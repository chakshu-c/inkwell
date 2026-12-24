import InkwellCore
import SwiftUI

/// The Diary page: the book itself, and a way to get about in it.
struct DiaryScreen: View {
    @ObservedObject private var model: AppModel
    @ObservedObject private var log: StudyLog
    private let settings: SettingsStore
    @StateObject private var reader = DiaryReader()
    @Environment(\.colorScheme) private var colorScheme

    init(model: AppModel) {
        self.model = model
        log = model.log
        settings = model.settings
    }

    var body: some View {
        let theme = settings.theme(systemIsDark: colorScheme == .dark)
        let sessions = model.sessionsSoFar
        let pages = reader.pages(sessions: sessions, notes: model.diary, calendar: model.statistics.calendar, today: model.statistics.today, showsEmpty: settings.diaryShowsEmptyDays)
        VStack(spacing: 0) {
            if let problem = model.diary.problem {
                Text(problem).font(.system(size: 13)).foregroundStyle(theme.quiet.color).padding(.top, 14).padding(.horizontal, 32)
            }
            BookView(
                reader: reader, pages: pages, style: style(theme), actions: actions,
                turn: settings.diaryTurn, motion: InkMotion.turning(settings.diaryTurnPace), sound: settings.pageSound, volume: settings.volume
            )
            controls(theme)
        }
    }

    private func style(_ theme: InkTheme) -> DiaryStyle {
        DiaryStyle(settings: settings, theme: theme, today: model.statistics.today, calendar: model.statistics.calendar.calendar, inProgress: model.inProgress?.id)
    }

    private var actions: DiaryActions {
        DiaryActions(
            subjectName: { [log] in log.name(of: $0) },
            note: { [model] in model.diary.note(on: $0) },
            write: { [model] in model.diary.write($0, on: $1) },
            report: { [log] outcome, entry in if let last = entry.sessionIDs.last { log.setOutcome(outcome, of: last) } },
            rename: { [log] words, entry in log.setAim(words, of: Set(entry.sessionIDs)) },
            workOn: { [model] in model.workAgain(on: $0.aim, subject: $0.subjectID) }
        )
    }

    private func controls(_ theme: InkTheme) -> some View {
        let style = PlateButtonStyle(theme: theme, height: 32, sidePadding: 11, fontSize: 14)
        return ZStack {
            HStack(spacing: 4) {
                Button { reader.turn(-1) } label: { Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold)) }
                    .disabled(reader.opening == 0)
                    .help("Earlier (←)")
                    .accessibilityLabel("Earlier")
                Menu {
                    ForEach(reader.months, id: \.self) { month in
                        Button(month.formatted(.dateTime.month(.wide).year())) { reader.open(at: month) }
                    }
                } label: {
                    Text(reader.title).monospacedDigit().frame(minWidth: 210)
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Go to a month")
                Button { reader.turn(1) } label: { Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)) }
                    .disabled(reader.isAtToday)
                    .help("Later (→)")
                    .accessibilityLabel("Later")
            }
            HStack {
                Spacer()
                Button("Today") { reader.openToday() }
                    .opacity(reader.isAtToday ? 0 : 1)
                    .disabled(reader.isAtToday)
            }
            .padding(.horizontal, 28)
        }
        .buttonStyle(style)
        .padding(.bottom, 14)
    }
}

extension InkMotion {
    /// The pace of the pages, which has a setting of its own.
    @MainActor static func turning(_ pace: Pace) -> InkMotion {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .none : InkMotion(stretch: pace.stretch, waves: 0)
    }
}

/// Where you are in the diary, shared by the book and the buttons under it.
@MainActor
final class DiaryReader: ObservableObject {
    @Published private(set) var opening = 0
    @Published private(set) var title = ""
    @Published private(set) var isAtToday = true
    private(set) var months: [Date] = []
    weak var book: Book?

    private struct Question: Equatable {
        var sessions: [StudySession]
        var written: Set<Date>
        var today: Date
        var showsEmpty: Bool
        var dayStartHour: Int
    }
    private var last: (question: Question, pages: [BookPage])?

    func turn(_ count: Int) { book?.turn(count) }
    func open(at day: Date) { if let opening = book?.openingHolding(day) { book?.go(to: opening) } }
    func openToday() { if let book { book.go(to: book.openings - 1) } }

    /// Every page there is. Worked out again only when what's on them has changed.
    func pages(sessions: [StudySession], notes: DiaryNotes, calendar: StudyCalendar, today: Date, showsEmpty: Bool) -> [BookPage] {
        let question = Question(sessions: sessions, written: Set(notes.notes.keys), today: today, showsEmpty: showsEmpty, dayStartHour: calendar.dayStartHour)
        if let last, last.question == question { return last.pages }
        let days = DiaryPages.days(sessions: sessions, notes: notes.notes, calendar: calendar, today: today, includingEmpty: showsEmpty)
        let title = BookPage.title(since: days.first?.day ?? today, days: days.filter { $0.seconds > 0 }.count, seconds: days.reduce(0) { $0 + $1.seconds })
        // Today always goes on the right, so what comes before it depends on how many days there are.
        let pages = (days.count.isMultiple(of: 2) ? [.endpaper, title] : [title]) + days.map(BookPage.day)
        var months: [Date] = []
        for day in days {
            let month = calendar.calendar.dateInterval(of: .month, for: day.day)?.start ?? day.day
            if months.last != month { months.append(month) }
        }
        self.months = months.reversed()
        last = (question, pages)
        return pages
    }

    func moved() {
        guard let book else { return }
        let left = book.day(at: 2 * book.opening), right = book.day(at: 2 * book.opening + 1)
        opening = book.opening
        isAtToday = book.opening == book.openings - 1
        title = Self.title(left, right)
    }

    /// "23 and 24 December 2026", as short as it can be.
    private static func title(_ left: Date?, _ right: Date?) -> String {
        let full = Date.FormatStyle.dateTime.day().month(.wide).year()
        guard let left, let right else { return (left ?? right)?.formatted(full) ?? "The front of the book" }
        let calendar = Calendar.current
        if calendar.isDate(left, equalTo: right, toGranularity: .month) {
            return "\(left.formatted(.dateTime.day())) and \(right.formatted(full))"
        }
        let isSameYear = calendar.isDate(left, equalTo: right, toGranularity: .year)
        return "\(left.formatted(isSameYear ? .dateTime.day().month(.wide) : full)) and \(right.formatted(full))"
    }
}

/// The book inside the SwiftUI page.
private struct BookView: NSViewRepresentable {
    let reader: DiaryReader
    let pages: [BookPage]
    let style: DiaryStyle
    let actions: DiaryActions
    let turn: PageTurn
    let motion: InkMotion
    let sound: String
    let volume: Double

    func makeNSView(context: Context) -> Book {
        let book = Book()
        reader.book = book
        // Not while SwiftUI is in the middle of drawing.
        book.moved = { [weak reader] in DispatchQueue.main.async { reader?.moved() } }
        return book
    }

    func updateNSView(_ book: Book, context: Context) {
        book.rustles = { Sounds.play(sound, volume: volume) }
        book.show(pages, style, actions, turn: turn, motion: motion)
    }
}
