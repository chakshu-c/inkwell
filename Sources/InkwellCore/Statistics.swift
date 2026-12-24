import Foundation

public enum StatsRange: String, CaseIterable, Codable, Identifiable, Sendable {
    case week, month, quarter, year

    public var id: String { rawValue }

    /// What one bar stands for.
    public var unit: Calendar.Component {
        switch self {
        case .week, .month: return .day
        case .quarter: return .weekOfYear
        case .year: return .month
        }
    }

    public var barCount: Int {
        switch self {
        case .week: return 7
        case .month: return 30
        case .quarter, .year: return 12
        }
    }
}

/// One bar in the graph.
public struct StudyBucket: Identifiable, Equatable, Sendable {
    /// First day covered, as midnight on that date.
    public var start: Date
    /// First day after the ones covered.
    public var end: Date
    public var secondsBySubject: [UUID: TimeInterval]

    public var id: Date { start }
    public var seconds: TimeInterval { secondsBySubject.values.reduce(0, +) }
}

/// Totals worked out from the log. Build it once per change to the log, then ask away.
public struct Statistics: Sendable {
    public let calendar: StudyCalendar
    public let today: Date
    private let byDay: [Date: [UUID: TimeInterval]]

    public init(sessions: [StudySession], calendar: StudyCalendar, now: Date = Date()) {
        self.calendar = calendar
        self.today = calendar.day(containing: now)
        var byDay: [Date: [UUID: TimeInterval]] = [:]
        for session in sessions {
            for segment in session.segments {
                for slice in calendar.slices(of: segment) {
                    byDay[slice.day, default: [:]][session.subjectID, default: 0] += slice.seconds
                }
            }
        }
        self.byDay = byDay
    }

    public func seconds(on day: Date) -> TimeInterval {
        byDay[day]?.values.reduce(0, +) ?? 0
    }

    public var secondsToday: TimeInterval { seconds(on: today) }

    /// One bucket per bar, oldest first, ending with the one that includes today.
    public func buckets(for range: StatsRange) -> [StudyBucket] {
        let base = calendar.calendar
        let last: Date
        switch range.unit {
        case .day: last = today
        case let unit: last = base.dateInterval(of: unit, for: today)?.start ?? today
        }

        var starts = (0..<range.barCount).reversed().map { back -> Date in
            base.startOfDay(for: base.date(byAdding: range.unit, value: -back, to: last) ?? last)
        }
        starts.append(base.startOfDay(for: base.date(byAdding: range.unit, value: 1, to: last) ?? last))

        var buckets = zip(starts, starts.dropFirst()).map {
            StudyBucket(start: $0, end: $1, secondsBySubject: [:])
        }
        guard let first = starts.first, let end = starts.last else { return buckets }
        for (day, subjects) in byDay where day >= first && day < end {
            guard let index = buckets.lastIndex(where: { $0.start <= day }) else { continue }
            buckets[index].secondsBySubject.merge(subjects, uniquingKeysWith: +)
        }
        return buckets
    }

    /// Days in a row with some study, counting back from today. An empty today doesn't
    /// break the streak, since the day isn't over, and neither does an empty day off.
    /// Days off are weekday numbers, with Sunday as 1.
    public func streak(daysOff: Set<Int> = []) -> Int {
        guard let first = byDay.keys.min() else { return 0 }
        var day = seconds(on: today) > 0 ? today : calendar.adding(-1, to: today)
        var count = 0
        while day >= first {
            if seconds(on: day) > 0 {
                count += 1
            } else if !daysOff.contains(calendar.calendar.component(.weekday, from: day)) {
                break
            }
            day = calendar.adding(-1, to: day)
        }
        return count
    }
}

public extension Array where Element == StudyBucket {
    var totalSeconds: TimeInterval { reduce(0) { $0 + $1.seconds } }

    /// Time per subject, most studied first.
    var subjectTotals: [(subjectID: UUID, seconds: TimeInterval)] {
        reduce(into: [UUID: TimeInterval]()) { totals, bucket in
            totals.merge(bucket.secondsBySubject, uniquingKeysWith: +)
        }
        .map { (subjectID: $0.key, seconds: $0.value) }
        .sorted { ($0.seconds, $1.subjectID.uuidString) > ($1.seconds, $0.subjectID.uuidString) }
    }
}
