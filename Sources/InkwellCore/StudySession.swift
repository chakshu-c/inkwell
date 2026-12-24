import Foundation

public struct Subject: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Archived subjects leave the pickers but keep their time in the graph.
    public var isArchived: Bool

    public init(id: UUID = UUID(), name: String, isArchived: Bool = false) {
        self.id = id
        self.name = name
        self.isArchived = isArchived
    }
}

/// One unbroken stretch of studying. Pausing ends a segment; resuming starts the next.
public struct Segment: Codable, Equatable, Sendable {
    public var start: Date
    public var seconds: TimeInterval

    public var end: Date { start.addingTimeInterval(seconds) }

    public init(start: Date, seconds: TimeInterval) {
        self.start = start
        self.seconds = seconds
    }
}

/// How it went with what you set out to do.
public enum Outcome: String, Codable, CaseIterable, Sendable {
    case done, partly, notYet
}

public struct StudySession: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var subjectID: UUID
    /// What you said you were working on.
    public var aim: String?
    public var outcome: Outcome?
    public var segments: [Segment]
    /// How long the block was meant to be. Nil when counting up or added by hand.
    public var plannedSeconds: TimeInterval?
    /// True when the block ran to its planned end.
    public var reachedPlan: Bool
    public var addedByHand: Bool

    public init(
        id: UUID = UUID(),
        subjectID: UUID,
        aim: String? = nil,
        outcome: Outcome? = nil,
        segments: [Segment] = [],
        plannedSeconds: TimeInterval? = nil,
        reachedPlan: Bool = false,
        addedByHand: Bool = false
    ) {
        self.id = id
        self.subjectID = subjectID
        self.aim = aim
        self.outcome = outcome
        self.segments = segments
        self.plannedSeconds = plannedSeconds
        self.reachedPlan = reachedPlan
        self.addedByHand = addedByHand
    }

    /// Time actually studied, without pauses.
    public var seconds: TimeInterval { segments.reduce(0) { $0 + $1.seconds } }
    public var start: Date { segments.first?.start ?? .distantPast }
    public var end: Date { segments.last?.end ?? .distantPast }
}
