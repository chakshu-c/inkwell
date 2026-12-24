import Combine
import Foundation

/// One thing you worked on, as it reads in the diary. Blocks that follow each other on the
/// same thing become a single entry.
public struct DiaryEntry: Equatable, Identifiable, Sendable {
    public var subjectID: UUID
    public var aim: String?
    public var outcome: Outcome?
    public var start: Date
    public var end: Date
    public var seconds: TimeInterval
    /// The blocks it's made of, oldest first.
    public var sessionIDs: [UUID]

    public var id: UUID { sessionIDs[0] }

    public init(subjectID: UUID, aim: String?, outcome: Outcome?, start: Date, end: Date, seconds: TimeInterval, sessionIDs: [UUID]) {
        self.subjectID = subjectID
        self.aim = aim
        self.outcome = outcome
        self.start = start
        self.end = end
        self.seconds = seconds
        self.sessionIDs = sessionIDs
    }
}

/// A page of the diary: everything from one day.
public struct DiaryDay: Equatable, Identifiable, Sendable {
    /// Midnight on that date.
    public var day: Date
    public var entries: [DiaryEntry]
    /// When you were studying, for drawing the day out along a line.
    public var stretches: [Segment]
    public var note: String

    public var id: Date { day }
    public var seconds: TimeInterval { entries.reduce(0) { $0 + $1.seconds } }

    public init(day: Date, entries: [DiaryEntry] = [], stretches: [Segment] = [], note: String = "") {
        self.day = day
        self.entries = entries
        self.stretches = stretches
        self.note = note
    }
}

public enum DiaryPages {
    /// Come back to something after longer than this and it gets an entry of its own.
    static let longestGap: TimeInterval = 2 * 3600

    /// One page a day, oldest first, always ending with today. Days with nothing on them are
    /// left out unless you want them.
    public static func days(
        sessions: [StudySession], notes: [Date: String], calendar: StudyCalendar, today: Date, includingEmpty: Bool = false
    ) -> [DiaryDay] {
        // A session belongs to the day you sat down, so that no entry is torn over two pages.
        let byDay = Dictionary(grouping: sessions) { calendar.day(containing: $0.start) }
        var dates = Set(byDay.keys).union(notes.keys).union([today])
        if includingEmpty, let first = dates.min() {
            var day = first
            while day < today {
                dates.insert(day)
                day = calendar.adding(1, to: day)
            }
        }
        return dates.sorted().map { day in
            let sessions = byDay[day] ?? []
            return DiaryDay(day: day, entries: entries(sessions), stretches: sessions.flatMap(\.segments), note: notes[day] ?? "")
        }
    }

    /// What a run of sessions reads like, oldest first.
    public static func entries(_ sessions: [StudySession]) -> [DiaryEntry] {
        var entries: [DiaryEntry] = []
        for session in sessions {
            if let last = entries.last, last.subjectID == session.subjectID, last.aim == session.aim,
               session.start.timeIntervalSince(last.end) < longestGap {
                entries[entries.count - 1].end = session.end
                entries[entries.count - 1].seconds += session.seconds
                entries[entries.count - 1].sessionIDs.append(session.id)
                // How it stands now is how the latest block went.
                entries[entries.count - 1].outcome = session.outcome ?? last.outcome
            } else {
                entries.append(DiaryEntry(
                    subjectID: session.subjectID, aim: session.aim, outcome: session.outcome,
                    start: session.start, end: session.end, seconds: session.seconds, sessionIDs: [session.id]
                ))
            }
        }
        return entries
    }
}

/// What you write on the diary's pages yourself, kept in `diary.json`.
@MainActor
public final class DiaryNotes: ObservableObject {
    /// By day, as midnight on that date. Days with nothing written aren't in here.
    @Published public private(set) var notes: [Date: String] = [:]
    @Published public private(set) var problem: String?

    public let fileURL: URL
    /// Always the same kind of calendar, whichever one the Mac is set to.
    private let calendar: Calendar
    private var canSave = true
    private var pendingSave: Task<Void, Never>?

    /// Dates are written as 2026-12-24, so a page keeps its date when you travel.
    private struct Contents: Codable {
        var version = 1
        var notes: [String: String]
    }

    public init(directory: URL, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
        fileURL = directory.appendingPathComponent("diary.json")
        load()
    }

    public func note(on day: Date) -> String { notes[day] ?? "" }

    public func write(_ text: String, on day: Date) {
        let isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard notes[day] ?? "" != (isEmpty ? "" : text) else { return }
        notes[day] = isEmpty ? nil : text
        // Someone may be typing, so wait for a pause.
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { self?.saveNow() }
        }
    }

    public func saveNow() {
        guard pendingSave != nil, canSave else { return }
        pendingSave?.cancel()
        pendingSave = nil
        let named = Dictionary(uniqueKeysWithValues: notes.map { (name(of: $0.key), $0.value) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try encoder.encode(Contents(notes: named)).write(to: fileURL, options: .atomic)
            problem = nil
        } catch {
            problem = "What you last wrote in the diary couldn't be saved: \(error.localizedDescription)"
        }
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let contents = try JSONDecoder().decode(Contents.self, from: Data(contentsOf: fileURL))
            for (name, text) in contents.notes { if let day = day(named: name) { notes[day] = text } }
        } catch {
            // Never write over a diary that can't be read: set it aside so it can be repaired.
            let aside = fileURL.deletingLastPathComponent()
                .appendingPathComponent("diary-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            do {
                try FileManager.default.moveItem(at: fileURL, to: aside)
                problem = "Your diary couldn't be read, so Inkwell started a new one. The old file is kept as \(aside.lastPathComponent)."
            } catch {
                problem = "Your diary couldn't be read or set aside. Check the file at \(fileURL.path)."
                canSave = false
            }
        }
    }

    private func name(of day: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func day(named name: String) -> Date? {
        let parts = name.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])).map(calendar.startOfDay)
    }
}
