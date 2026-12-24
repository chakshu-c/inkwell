import Foundation

/// How the timer behaves: lengths, breaks, and what starts by itself.
public struct TimerPlan: Codable, Equatable, Sendable {
    public enum Style: String, Codable, CaseIterable, Sendable {
        /// Focus for a set time, then take a break.
        case blocks
        /// Count up until you stop.
        case openEnded
    }

    public var style: Style = .blocks

    // Lengths are in seconds.
    public var focus: TimeInterval = 25 * 60
    public var shortBreak: TimeInterval = 5 * 60
    public var longBreak: TimeInterval = 15 * 60
    public var blocksBeforeLongBreak = 4

    public var takesBreaks = true
    public var startsBreaksAutomatically = true
    public var startsFocusAutomatically = false

    /// Keeps counting once a block is up, until you take your break.
    public var goesIntoOvertime = false
    /// How long before the end to say so, in seconds. 0 says nothing.
    public var warning: TimeInterval = 0

    public init() {}
}

public enum Phase: String, Codable, Sendable {
    case focus, shortBreak, longBreak

    public var isBreak: Bool { self != .focus }
}

public enum PauseReason: String, Codable, Sendable {
    case user, locked, asleep, away
}

public enum TimerStatus: Equatable, Sendable {
    /// Waiting to be started.
    case ready
    case running
    case paused(PauseReason)

    public var isPaused: Bool {
        if case .paused = self { return true }
        return false
    }
}

/// Where the timer gets the time from. Tests swap in a clock they control.
public struct TimeSource {
    /// Time of day. Used for when a session happened, and for breaks.
    public var date: () -> Date
    /// Seconds the Mac has been awake. It stands still during sleep, so time asleep is
    /// never counted as study.
    public var uptime: () -> TimeInterval

    public init(date: @escaping () -> Date, uptime: @escaping () -> TimeInterval) {
        self.date = date
        self.uptime = uptime
    }

    public static var system: TimeSource {
        TimeSource(date: { Date() }, uptime: { ProcessInfo.processInfo.systemUptime })
    }
}
