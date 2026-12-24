import Combine
import Foundation

/// The timer itself. It knows nothing about windows: it moves between focus and breaks,
/// and hands over a `StudySession` each time a stretch of focus ends.
@MainActor
public final class TimerEngine: ObservableObject {
    public enum Event: Equatable, Sendable {
        case started(Phase)
        case paused(PauseReason)
        case resumed
        /// There's as much time left as you asked to be warned about.
        case nearlyDone(Phase)
        /// The block is up, but it goes on counting until you take your break.
        case timeIsUp
        /// The phase ran to its end by itself.
        case finished(Phase)
        /// You ended the session and the timer went back to the start.
        case ended
    }

    /// Anything shorter is treated as a slip of the finger and not logged.
    public static let shortestLoggedSession: TimeInterval = 5

    @Published public private(set) var phase: Phase = .focus
    @Published public private(set) var status: TimerStatus = .ready
    @Published public private(set) var elapsed: TimeInterval = 0
    /// Length of the current phase. Nil while counting up.
    @Published public private(set) var duration: TimeInterval?
    /// Focus blocks finished since the last long break.
    @Published public private(set) var blocksDone = 0

    /// Changing the plan mid-block leaves the running block alone and applies to the next one.
    public var plan: TimerPlan {
        didSet { if status == .ready { duration = plannedDuration } }
    }

    /// Changing the subject mid-block relabels the whole block.
    public var subjectID: UUID {
        didSet { draft?.subjectID = subjectID }
    }

    /// What you're working on. Changing it mid-block relabels the whole block too.
    public var aim: String? {
        didSet { draft?.aim = aim }
    }

    public var onEvent: (Event) -> Void = { _ in }
    public var onSessionLogged: (StudySession) -> Void = { _ in }
    /// Asked before focus starts by itself, so nothing is logged while nobody is there.
    public var mayStartUnattended: () -> Bool = { true }

    private let time: TimeSource
    /// Elapsed time from before the current run.
    private var banked: TimeInterval = 0
    private var runningSince: TimeInterval?

    private var hasWarned = false
    private var saidTimeIsUp = false

    private var draft: StudySession?
    private var segmentStart: Date?
    private var segmentBase: TimeInterval = 0

    public init(plan: TimerPlan = TimerPlan(), subjectID: UUID, time: TimeSource = .system) {
        self.plan = plan
        self.subjectID = subjectID
        self.time = time
        self.duration = plannedDuration
    }

    // MARK: Reading the timer

    public var remaining: TimeInterval? {
        duration.map { max(0, $0 - elapsed) }
    }

    /// Time spent past the end of the block. Nil until then.
    public var overtime: TimeInterval? {
        guard saidTimeIsUp, let duration, elapsed >= duration else { return nil }
        return elapsed - duration
    }

    /// Whole seconds to show: time left when counting down, time so far when counting up,
    /// and the extra time once a block goes over.
    public var displaySeconds: Int {
        if let overtime { return Int(overtime) }
        if let remaining {
            // Round up so a 25 minute block opens on 25:00. The small allowance absorbs
            // floating point noise right on a second.
            return max(0, Int((remaining - 0.02).rounded(.up)))
        }
        return Int(elapsed)
    }

    /// Length of the ruler beside the ink. Counting up uses an hour and refills each hour.
    public var scaleSeconds: TimeInterval { max(1, duration ?? 3600) }

    /// How full the screen is. Focus drains it from 1 to 0, a break fills it back up.
    public var inkLevel: Double {
        let progress: Double
        if let duration {
            progress = duration > 0 ? min(1, elapsed / duration) : 1
        } else {
            progress = elapsed.truncatingRemainder(dividingBy: 3600) / 3600
        }
        return phase.isBreak ? progress : 1 - progress
    }

    public var isIdle: Bool { status == .ready && phase == .focus && blocksDone == 0 }

    /// The block being timed right now, including the part not logged yet. Saved to disk
    /// every so often so a crash or flat battery costs seconds rather than the whole block.
    public var unfinishedSession: StudySession? {
        guard var copy = draft else { return nil }
        if let segmentStart {
            appendSegment(to: &copy, start: segmentStart)
        }
        return copy.seconds >= Self.shortestLoggedSession ? copy : nil
    }

    /// Focus time in the current block.
    public var focusSecondsInProgress: TimeInterval { phase == .focus ? elapsed : 0 }

    // MARK: Controls

    /// Starts, pauses or resumes, whichever makes sense now.
    public func toggle() {
        switch status {
        case .ready: start()
        case .running: pause()
        case .paused: resume()
        }
    }

    public func start() {
        guard status == .ready else { return }
        duration = plannedDuration
        elapsed = 0
        banked = 0
        hasWarned = false
        saidTimeIsUp = false
        if phase == .focus {
            draft = StudySession(subjectID: subjectID, aim: aim, plannedSeconds: duration)
        }
        beginRunning()
        onEvent(.started(phase))
    }

    public func pause(_ reason: PauseReason = .user) {
        // A break is time away from the desk: locking the Mac shouldn't stop it.
        guard !(phase.isBreak && reason != .user) else { return }
        guard catchUp() else { return }
        stopRunning()
        status = .paused(reason)
        onEvent(.paused(reason))
    }

    /// Pauses because nobody has touched the Mac for `idle` seconds, and hands that time back.
    public func pauseForAbsence(lasting idle: TimeInterval) {
        guard phase == .focus, catchUp() else { return }
        elapsed = max(segmentBase, elapsed - idle)
        stopRunning()
        status = .paused(.away)
        onEvent(.paused(.away))
    }

    public func resume() {
        guard status.isPaused else { return }
        beginRunning()
        onEvent(.resumed)
    }

    /// Ends focus early and goes straight to the break. The time so far is logged.
    public func takeBreak() {
        guard phase == .focus, status != .ready, plan.takesBreaks else { return }
        if status == .running, !catchUp() { return }
        finish(byUser: true)
    }

    /// Ends or skips the break and starts focusing.
    public func skipBreak() {
        guard phase.isBreak else { return }
        if status == .running, !catchUp() { return }
        finish(byUser: true)
    }

    public func extend(by seconds: TimeInterval) {
        guard status != .ready, let duration else { return }
        // Past the end, the extra time counts from now.
        self.duration = max(duration, elapsed) + seconds
        draft?.plannedSeconds = self.duration
        draft?.reachedPlan = false
        saidTimeIsUp = false
        if let remaining, remaining > plan.warning { hasWarned = false }
    }

    /// Stops, logs what was studied and returns to the start.
    public func end() {
        guard !isIdle else { return }
        if status == .running { _ = catchUp() }
        if phase == .focus, status != .ready {
            stopRunning()
            logDraft()
        }
        runningSince = nil
        blocksDone = 0
        prepare(.focus)
        onEvent(.ended)
    }

    /// `elapsed` as of this moment rather than the last tick.
    public var elapsedNow: TimeInterval {
        guard status == .running, let runningSince else { return elapsed }
        return max(0, banked + clock - runningSince)
    }

    /// Call at least once a second while running.
    public func tick() {
        guard status == .running else { return }
        elapsed = elapsedNow
        guard let duration else { return }
        if elapsed < duration {
            if plan.warning > 0, plan.warning < duration, duration - elapsed <= plan.warning, !hasWarned {
                hasWarned = true
                onEvent(.nearlyDone(phase))
            }
        } else if phase == .focus, plan.goesIntoOvertime {
            guard !saidTimeIsUp else { return }
            saidTimeIsUp = true
            draft?.reachedPlan = true
            onEvent(.timeIsUp)
        } else {
            elapsed = duration
            finish(byUser: false)
        }
    }

    // MARK: Moving between phases

    private var plannedDuration: TimeInterval? {
        switch phase {
        case .focus: return plan.style == .blocks ? plan.focus : nil
        case .shortBreak: return plan.shortBreak
        case .longBreak: return plan.longBreak
        }
    }

    /// Focus runs on uptime, so sleep never counts. Breaks run on the time of day, so
    /// closing the lid during a break doesn't stretch it.
    private var clock: TimeInterval {
        phase.isBreak ? time.date().timeIntervalSinceReferenceDate : time.uptime()
    }

    /// Brings `elapsed` up to date. False when that finished the phase, in which case
    /// whatever was asked for no longer applies.
    private func catchUp() -> Bool {
        guard status == .running else { return false }
        let before = phase
        let blocks = blocksDone
        tick()
        return status == .running && phase == before && blocksDone == blocks
    }

    private func beginRunning() {
        runningSince = clock
        if phase == .focus {
            segmentStart = time.date()
            segmentBase = elapsed
        }
        status = .running
    }

    private func stopRunning() {
        banked = elapsed
        runningSince = nil
        if let segmentStart, draft != nil {
            appendSegment(to: &draft!, start: segmentStart)
        }
        segmentStart = nil
    }

    private func appendSegment(to session: inout StudySession, start: Date) {
        let seconds = ((elapsed - segmentBase) * 10).rounded() / 10
        guard seconds >= 0.5 else { return }
        session.segments.append(Segment(start: start, seconds: seconds))
    }

    private func finish(byUser: Bool) {
        let finished = phase
        stopRunning()

        let next: Phase
        switch finished {
        case .focus:
            draft?.reachedPlan = !byUser || saidTimeIsUp
            logDraft()
            blocksDone += 1
            if plan.takesBreaks {
                next = blocksDone % max(1, plan.blocksBeforeLongBreak) == 0 ? .longBreak : .shortBreak
            } else {
                next = .focus
            }
        case .shortBreak:
            next = .focus
        case .longBreak:
            blocksDone = 0
            next = .focus
        }

        prepare(next)
        if !byUser { onEvent(.finished(finished)) }

        let startsItself = next.isBreak
            ? plan.startsBreaksAutomatically
            : plan.startsFocusAutomatically && mayStartUnattended()
        if byUser || startsItself { start() }
    }

    private func prepare(_ phase: Phase) {
        self.phase = phase
        status = .ready
        elapsed = 0
        banked = 0
        saidTimeIsUp = false
        duration = plannedDuration
    }

    private func logDraft() {
        guard let session = draft else { return }
        draft = nil
        if session.seconds >= Self.shortestLoggedSession {
            onSessionLogged(session)
        }
    }
}
