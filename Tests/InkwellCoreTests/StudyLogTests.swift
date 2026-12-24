import Foundation
import Testing
@testable import InkwellCore

private func calendar(_ zone: String, dayStart: Int) -> StudyCalendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.firstWeekday = 2
    return StudyCalendar(calendar: calendar, dayStartHour: dayStart)
}

private func date(_ text: String, _ zone: String = "UTC") -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: zone)
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter.date(from: text)!
}

private func session(_ start: String, minutes: Double, subject: UUID = UUID(), zone: String = "UTC") -> StudySession {
    StudySession(subjectID: subject, segments: [Segment(start: date(start, zone), seconds: minutes * 60)])
}

@Suite struct StudyCalendarTests {
    @Test func lateNightCountsTowardsTheDayBefore() {
        let study = calendar("UTC", dayStart: 4)
        #expect(study.day(containing: date("2026-12-24 01:30")) == date("2026-12-23 00:00"))
        #expect(study.day(containing: date("2026-12-24 03:59")) == date("2026-12-23 00:00"))
        #expect(study.day(containing: date("2026-12-24 04:00")) == date("2026-12-24 00:00"))
        #expect(calendar("UTC", dayStart: 0).day(containing: date("2026-12-24 00:00")) == date("2026-12-24 00:00"))
    }

    @Test func aSessionAcrossTheBoundaryIsShared() {
        let midnight = calendar("UTC", dayStart: 0).slices(of: Segment(start: date("2026-12-23 23:40"), seconds: 3600))
        #expect(midnight.map(\.seconds) == [1200, 2400])
        #expect(midnight.map(\.day) == [date("2026-12-23 00:00"), date("2026-12-24 00:00")])

        let four = calendar("UTC", dayStart: 4).slices(of: Segment(start: date("2026-12-23 23:40"), seconds: 3600))
        #expect(four.map(\.seconds) == [3600])
        #expect(four.map(\.day) == [date("2026-12-23 00:00")])
    }

    /// Clock changes make days 23 or 25 hours long, and in some places midnight itself is
    /// skipped. No time may be lost or counted twice.
    @Test(arguments: [
        ("Europe/London", "2026-03-28 20:00"), ("Europe/London", "2026-10-24 20:00"),
        ("America/New_York", "2026-03-07 20:00"), ("America/New_York", "2026-10-31 20:00"),
        ("Asia/Beirut", "2026-03-28 20:00"), ("America/Sao_Paulo", "2018-11-03 20:00"),
        ("Asia/Kolkata", "2026-12-23 20:00"),
    ], [0, 2, 4])
    func clockChangesLoseNothing(place: (zone: String, start: String), dayStart: Int) {
        let study = calendar(place.zone, dayStart: dayStart)
        let segment = Segment(start: date(place.start, place.zone), seconds: 40 * 3600)
        let slices = study.slices(of: segment)
        #expect(abs(slices.reduce(0) { $0 + $1.seconds } - segment.seconds) < 0.001)
        #expect(slices.map(\.day) == slices.map(\.day).sorted())
        #expect(Set(slices.map(\.day)).count == slices.count)
        #expect(slices.count <= 3)
    }
}

@Suite struct StatisticsTests {
    let maths = UUID(), physics = UUID()

    @Test(arguments: StatsRange.allCases)
    func barsAreContiguousAndEndToday(range: StatsRange) {
        let study = calendar("Europe/London", dayStart: 4)
        let now = date("2026-12-24 15:30", "Europe/London")
        let stats = Statistics(sessions: [], calendar: study, now: now)
        let buckets = stats.buckets(for: range)
        #expect(buckets.count == range.barCount)
        for (a, b) in zip(buckets, buckets.dropFirst()) { #expect(a.end == b.start) }
        #expect(buckets.last!.start <= stats.today && stats.today < buckets.last!.end)
    }

    @Test func totalsLandInTheRightBars() {
        let study = calendar("UTC", dayStart: 4)
        let sessions = [
            session("2026-12-24 10:00", minutes: 25, subject: maths),
            session("2026-12-24 11:00", minutes: 50, subject: physics),
            session("2026-12-24 01:00", minutes: 30, subject: maths),
            session("2026-12-18 09:00", minutes: 60, subject: maths),
            session("2026-12-17 09:00", minutes: 90, subject: maths),
        ]
        let stats = Statistics(sessions: sessions, calendar: study, now: date("2026-12-24 15:30"))
        #expect(stats.secondsToday == 75 * 60)
        let week = stats.buckets(for: .week)
        #expect(week.map { $0.seconds / 60 } == [60, 0, 0, 0, 0, 30, 75])
        #expect(week.subjectTotals.map(\.subjectID) == [maths, physics])
        #expect(week.subjectTotals.map { $0.seconds / 60 } == [115, 50])
        #expect(stats.buckets(for: .month).totalSeconds == 255 * 60)
        #expect(stats.buckets(for: .quarter).totalSeconds == 255 * 60)
        #expect(stats.buckets(for: .year).totalSeconds == 255 * 60)
    }

    @Test func streaksCountBackFromTodayOrYesterday() {
        let study = calendar("UTC", dayStart: 0)
        let days = ["2026-12-20 10:00", "2026-12-22 10:00", "2026-12-23 10:00"].map { session($0, minutes: 30) }
        func streak(_ sessions: [StudySession], _ now: String) -> Int {
            Statistics(sessions: sessions, calendar: study, now: date(now)).streak()
        }
        #expect(streak(days, "2026-12-24 09:00") == 2)
        #expect(streak(days + [session("2026-12-24 08:00", minutes: 5)], "2026-12-24 09:00") == 3)
        #expect(streak(days, "2026-12-25 09:00") == 0)
        #expect(streak([], "2026-12-25 09:00") == 0)
    }

    @Test func daysOffNeitherCountNorBreakAStreak() {
        let study = calendar("UTC", dayStart: 0)
        // Thursday, Friday, then nothing at the weekend, then Monday.
        let days = ["2026-12-17 10:00", "2026-12-18 10:00", "2026-12-21 10:00"].map { session($0, minutes: 30) }
        let stats = Statistics(sessions: days, calendar: study, now: date("2026-12-21 18:00"))
        #expect(stats.streak() == 1)
        #expect(stats.streak(daysOff: [1, 7]) == 3)
        #expect(stats.streak(daysOff: Set(1...7)) == 3)
    }
}

@MainActor
@Suite struct StudyLogTests {
    private let scratch = ScratchFolder()
    var folder: URL { scratch.url }

    @Test func everythingSurvivesARestart() throws {
        let log = StudyLog(directory: folder)
        let maths = try #require(log.addSubject(named: " Linear algebra "))
        #expect(maths.name == "Linear algebra")
        let later = session("2026-12-24 10:00", minutes: 25, subject: maths.id)
        let earlier = session("2026-12-23 10:00", minutes: 50, subject: maths.id)
        log.add(later)
        log.add(earlier)

        let reopened = StudyLog(directory: folder)
        #expect(reopened.sessions == [earlier, later])
        #expect(reopened.subjects == log.subjects)
        #expect(reopened.problem == nil)
    }

    @Test func aDamagedLogIsSetAsideNotOverwritten() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("study-log.json")
        try Data("{ \"sessions\": [oops".utf8).write(to: file)
        let log = StudyLog(directory: folder)
        #expect(log.problem != nil)
        log.add(session("2026-12-24 10:00", minutes: 25))
        let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("unreadable") }
        #expect(kept.count == 1)
        #expect(try String(contentsOf: folder.appendingPathComponent(kept[0]), encoding: .utf8) == "{ \"sessions\": [oops")
        #expect(StudyLog(directory: folder).sessions.count == 1)
    }

    @Test func aCrashedBlockComesBackExactlyOnce() {
        let block = session("2026-12-24 10:00", minutes: 12)
        StudyLog(directory: folder).saveUnfinished(block)
        #expect(StudyLog(directory: folder).sessions == [block])
        #expect(StudyLog(directory: folder).sessions == [block])

        // Logged, then crashed before the copy was cleared.
        let log = StudyLog(directory: folder)
        log.saveUnfinished(block)
        #expect(StudyLog(directory: folder).sessions == [block])
    }

    @Test func failedSavesAreReported() throws {
        let log = StudyLog(directory: folder)
        try FileManager.default.removeItem(at: folder)
        log.add(session("2026-12-24 10:00", minutes: 25))
        #expect(log.problem?.contains("couldn't be saved") == true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        log.add(session("2026-12-24 11:00", minutes: 25))
        #expect(log.problem == nil)
        #expect(StudyLog(directory: folder).sessions.count == 2)
    }

    @Test func removingASubjectKeepsItsTime() throws {
        let log = StudyLog(directory: folder)
        let general = log.activeSubjects[0]
        log.removeSubject(general.id)
        #expect(log.activeSubjects.count == 1)

        let maths = try #require(log.addSubject(named: "Maths"))
        log.add(session("2026-12-24 10:00", minutes: 25, subject: maths.id))
        log.removeSubject(maths.id)
        #expect(log.activeSubjects == [general])
        #expect(log.name(of: maths.id) == "Maths")
        #expect(log.sessions.count == 1)

        #expect(log.addSubject(named: "maths")?.id == maths.id)
        #expect(log.activeSubjects.count == 2)
    }

    @Test func editsAndDeletesAreKept() {
        let log = StudyLog(directory: folder)
        var first = session("2026-12-24 10:00", minutes: 25)
        let second = session("2026-12-24 11:00", minutes: 25)
        log.add(first)
        log.add(second)
        first.segments = [Segment(start: date("2026-12-24 12:00"), seconds: 600)]
        log.update(first)
        #expect(log.sessions.map(\.id) == [second.id, first.id])
        log.deleteSession(second.id)
        #expect(StudyLog(directory: folder).sessions == [first])
    }
}

@MainActor
@Suite struct AimLogTests {
    private let scratch = ScratchFolder()
    var folder: URL { scratch.url }

    private func said(_ aim: String?, _ start: String, _ outcome: Outcome? = nil) -> StudySession {
        var session = session(start, minutes: 25)
        (session.aim, session.outcome) = (aim, outcome)
        return session
    }

    @Test func remembersWhatYouWorkedOnNewestFirst() {
        let log = StudyLog(directory: folder)
        [said("Essay", "2026-12-20 10:00"), said("Lab report", "2026-12-21 10:00"), said("essay", "2026-12-22 10:00"), said(nil, "2026-12-23 10:00")].forEach(log.add)
        #expect(log.recentAims(5) == ["essay", "Lab report"] && log.recentAims(1) == ["essay"])
    }

    @Test func somethingIsOpenUntilItLastWentWell() {
        let log = StudyLog(directory: folder)
        [said("Essay", "2026-12-20 10:00", .partly), said("Lab report", "2026-12-21 10:00", .notYet), said("Reading", "2026-12-21 12:00"),
         said("Essay", "2026-12-22 10:00", .done), said("Proof", "2026-12-23 10:00", .partly)].forEach(log.add)
        #expect(log.openAims(since: date("2026-12-01 00:00"), limit: 9).map(\.aim) == ["Proof", "Lab report"])
        #expect(log.openAims(since: date("2026-12-22 00:00"), limit: 9).map(\.aim) == ["Proof"])
        #expect(log.openAims(since: date("2026-12-01 00:00"), limit: 1).map(\.aim) == ["Proof"])
        log.setOutcome(.done, of: log.sessions.last!.id)
        #expect(StudyLog(directory: folder).openAims(since: date("2026-12-01 00:00"), limit: 9).map(\.aim) == ["Lab report"])
    }

    @Test func rewordingChangesOnlyThoseSessions() {
        let log = StudyLog(directory: folder)
        [said("Esay", "2026-12-20 10:00"), said("Esay", "2026-12-20 11:00"), said("Other", "2026-12-20 12:00")].forEach(log.add)
        log.setAim(" Essay ", of: Set(log.sessions.prefix(2).map(\.id)))
        #expect(StudyLog(directory: folder).sessions.map(\.aim) == ["Essay", "Essay", "Other"])
        log.setAim("  ", of: [log.sessions[2].id])
        #expect(StudyLog(directory: folder).sessions.map(\.aim) == ["Essay", "Essay", nil])
    }

    @Test func logsFromBeforeThereWerePhrasesStillOpen() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = UUID().uuidString, subject = UUID().uuidString
        let old = """
        {"version":1,"subjects":[{"id":"\(subject)","name":"Maths","isArchived":false}],"sessions":[{"id":"\(id)","subjectID":"\(subject)","segments":[{"start":"2026-12-20T10:00:00Z","seconds":1500}],"plannedSeconds":1500,"reachedPlan":true,"addedByHand":false}]}
        """
        try Data(old.utf8).write(to: folder.appendingPathComponent("study-log.json"))
        let log = StudyLog(directory: folder)
        #expect(log.problem == nil && log.sessions.count == 1 && log.sessions[0].aim == nil && log.sessions[0].outcome == nil)
    }
}

@MainActor
@Suite struct DiaryTests {
    let maths = UUID(), physics = UUID()
    private let scratch = ScratchFolder()
    var folder: URL { scratch.url }

    private func block(_ start: String, _ minutes: Double, _ subject: UUID, _ aim: String?, _ outcome: Outcome? = nil) -> StudySession {
        var session = session(start, minutes: minutes, subject: subject)
        (session.aim, session.outcome) = (aim, outcome)
        return session
    }

    @Test func blocksOnTheSameThingBecomeOneEntry() {
        let entries = DiaryPages.entries([
            block("2026-12-24 09:00", 25, maths, "Set 7", .partly), block("2026-12-24 09:30", 25, maths, "Set 7", .done),
            block("2026-12-24 10:00", 25, physics, "Set 7"), block("2026-12-24 10:30", 25, maths, "Set 7"),
            block("2026-12-24 15:00", 25, maths, "Set 7"),
        ])
        #expect(entries.map { $0.seconds / 60 } == [50, 25, 25, 25], "a new subject or a long gap starts a new entry")
        #expect(entries[0].outcome == .done && entries[0].sessionIDs.count == 2)
        #expect(entries[0].start == date("2026-12-24 09:00") && entries[0].end == date("2026-12-24 09:55"))
    }

    @Test func thereIsAPageForEveryDayWithSomethingOnItAndToday() {
        let study = calendar("UTC", dayStart: 4), today = date("2026-12-24 00:00")
        let sessions = [block("2026-12-20 23:50", 30, maths, nil), block("2026-12-22 02:00", 30, maths, nil)]
        let notes = [date("2026-12-23 00:00"): "Tired"]
        func days(_ empty: Bool) -> [Int] {
            DiaryPages.days(sessions: sessions, notes: notes, calendar: study, today: today, includingEmpty: empty).map { study.calendar.component(.day, from: $0.day) }
        }
        #expect(days(false) == [20, 21, 23, 24], "two in the morning belongs to the evening before")
        #expect(days(true) == [20, 21, 22, 23, 24])
        #expect(DiaryPages.days(sessions: [], notes: [:], calendar: study, today: today).map(\.day) == [today])
    }

    @Test func notesSurviveARestartAndATrip() throws {
        let london = TimeZone(identifier: "Europe/London")!, tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let diary = DiaryNotes(directory: folder, timeZone: london)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        diary.write("Third floor after four.\nAsk Priya.", on: date("2026-12-24 00:00", "Europe/London"))
        diary.saveNow()
        #expect(DiaryNotes(directory: folder, timeZone: london).note(on: date("2026-12-24 00:00", "Europe/London")) == "Third floor after four.\nAsk Priya.")
        #expect(DiaryNotes(directory: folder, timeZone: tokyo).note(on: date("2026-12-24 00:00", "Asia/Tokyo")) == "Third floor after four.\nAsk Priya.")
        diary.write("  \n", on: date("2026-12-24 00:00", "Europe/London"))
        diary.saveNow()
        #expect(DiaryNotes(directory: folder, timeZone: london).notes.isEmpty)
    }

    @Test func aDamagedDiaryIsSetAsideNotOverwritten() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{ oops".utf8).write(to: folder.appendingPathComponent("diary.json"))
        let diary = DiaryNotes(directory: folder)
        #expect(diary.problem != nil && diary.notes.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("unreadable") }.count == 1)
    }

    @Test func readsWellAsText() {
        let days = DiaryPages.days(
            sessions: [block("2026-12-23 09:00", 50, maths, "Set 7", .done), block("2026-12-23 11:00", 25, physics, nil)],
            notes: [date("2026-12-23 00:00"): "Ask Priya."], calendar: calendar("UTC", dayStart: 4), today: date("2026-12-24 00:00")
        )
        let text = DiaryExport.text(days: days, subjectName: { $0 == maths ? "Maths" : "Physics" }, timeZone: TimeZone(identifier: "UTC")!)
        #expect(text.contains("Set 7 (Maths, 50m): done\n") && text.contains("Physics (25m)\n\nAsk Priya.\n"))
        #expect(!text.contains("24"), "a day with nothing on it is left out")
    }
}

@Suite struct TextTests {
    @Test func csvCopesWithAwkwardNames() {
        let subject = UUID()
        let one = session("2026-12-24 10:00", minutes: 25, subject: subject)
        func row(_ name: String) -> String {
            CSVExport.text(sessions: [one], subjectName: { _ in name }, timeZone: TimeZone(identifier: "UTC")!)
                .components(separatedBy: "\r\n")[1]
        }
        #expect(row("Maths") == "2026-12-24,10:00,10:25,Maths,,,25.0,,no")
        #expect(row("Maths, \"pure\"") == "2026-12-24,10:00,10:25,\"Maths, \"\"pure\"\"\",,,25.0,,no")
        #expect(row("=1+1") == "2026-12-24,10:00,10:25,'=1+1,,,25.0,,no")
        var said = one
        (said.aim, said.outcome) = ("Set 7, part 2", .partly)
        #expect(CSVExport.text(sessions: [said], subjectName: { _ in "Maths" }, timeZone: TimeZone(identifier: "UTC")!)
            .contains("2026-12-24,10:00,10:25,Maths,\"Set 7, part 2\",some of it,25.0,,no"))
    }

    @Test func timesReadNaturally() {
        #expect(TimeText.clock(0) == "0:00")
        #expect(TimeText.clock(59) == "0:59")
        #expect(TimeText.clock(1500) == "25:00")
        #expect(TimeText.clock(3661) == "1:01:01")
        #expect(TimeText.amount(0) == "0m")
        #expect(TimeText.amount(30) == "under 1m")
        #expect(TimeText.amount(1500) == "25m")
        #expect(TimeText.amount(6000) == "1h 40m")
        #expect(TimeText.amount(7200) == "2h")
    }
}

/// A folder for one test, gone again afterwards.
final class ScratchFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("inkwell-tests-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: url) }
}
