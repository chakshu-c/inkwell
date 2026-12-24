import Foundation

/// Decides which day a moment belongs to. With the day starting at 4 AM, studying until
/// 1 AM still counts towards the evening you sat down.
public struct StudyCalendar: Sendable {
    public var calendar: Calendar
    public var dayStartHour: Int

    public init(calendar: Calendar = .current, dayStartHour: Int = 0) {
        self.calendar = calendar
        self.dayStartHour = min(max(dayStartHour, 0), 23)
    }

    /// The day (as midnight on that date) that `date` counts towards.
    public func day(containing date: Date) -> Date {
        let midnight = calendar.startOfDay(for: date)
        guard dayStartHour > 0, date < start(of: midnight) else { return midnight }
        return adding(-1, to: midnight)
    }

    /// The moment a study day begins.
    public func start(of day: Date) -> Date {
        guard dayStartHour > 0 else { return day }
        var parts = calendar.dateComponents([.era, .year, .month, .day], from: day)
        parts.hour = dayStartHour
        return calendar.date(from: parts) ?? day
    }

    public func adding(_ days: Int, to day: Date) -> Date {
        let moved = calendar.date(byAdding: .day, value: days, to: day) ?? day
        return calendar.startOfDay(for: moved)
    }

    /// Cuts a segment at each day boundary, so a session past the boundary is shared
    /// between both days.
    public func slices(of segment: Segment) -> [(day: Date, seconds: TimeInterval)] {
        var result: [(day: Date, seconds: TimeInterval)] = []
        var cursor = segment.start
        var left = segment.seconds
        while left > 0 {
            let day = day(containing: cursor)
            let boundary = start(of: adding(1, to: day))
            let room = boundary.timeIntervalSince(cursor)
            let taken = room > 0 ? min(left, room) : left
            result.append((day, taken))
            cursor = cursor.addingTimeInterval(taken)
            left -= taken
        }
        return result
    }
}
