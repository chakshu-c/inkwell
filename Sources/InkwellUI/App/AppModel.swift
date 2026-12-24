import AppKit
import Combine
import InkwellCore

/// Ties everything together: the timer, the log, the settings and what's on screen.
@MainActor
public final class AppModel: ObservableObject {
    public let engine: TimerEngine
    public let log: StudyLog
    public let settings: SettingsStore
    public let diary: DiaryNotes
    let draft = AimDraft()

    @Published public private(set) var statistics: Statistics
    @Published public private(set) var overlayIsVisible = false
    /// When the ink was last disturbed, which sets off its wave.
    @Published private(set) var disturbedAt = Date.distantPast
    @Published private(set) var refusedShortcuts: Set<ShortcutAction> = []
    /// What ran to its end, until you start the next thing.
    @Published private(set) var justFinished: Phase?
    /// The block that just ended, until you've said how it went.
    @Published private(set) var review: Review?
    /// The block being timed as it would be logged now, to the minute.
    @Published private(set) var inProgress: StudySession?
    /// Set while the timer is asking what you're working on.
    @Published private(set) var question: AimQuestion?

    struct Review: Equatable {
        var session: UUID
        var aim: String
    }

    struct AimQuestion: Equatable {
        /// Answering it starts the timer.
        var startsTimer: Bool
        /// A new number each time, so asking again puts the cursor back.
        var number: Int
    }

    /// Set by the app delegate, which owns the windows.
    var openWindow: (MainTab?) -> Void = { _ in }
    var openSettings: (SettingsPage?) -> Void = { _ in }
    /// Called whenever the overlay may need to appear, disappear or change form.
    var overlayChanged: () -> Void = {}
    /// Called when what the timer shows has changed, at least once a second while it runs.
    var faceChanged: () -> Void = {}
    /// Called when there's something to tell you, once whatever follows is on screen.
    var hasNews: () -> Void = {}

    private let hotKeys = HotKeys()
    private var ticker: Timer?
    private var nagging: Timer?
    private var activity: NSObjectProtocol?
    private var subscriptions: Set<AnyCancellable> = []
    private var lastUnfinishedSave = Date.distantPast
    private var screenIsLocked = false
    /// A form you switched to by hand. It lasts until this block or break is over, so going
    /// full screen for once doesn't make every block after it full screen as well.
    private var passingPresence: Presence?
    private var newsIsDue = false
    private var remindersGiven = 0

    public init(directory: URL, time: TimeSource = .system) {
        let settings = SettingsStore(directory: directory)
        let log = StudyLog(directory: directory)
        let subject = log.activeSubjects.first { $0.id == settings.values.subjectID } ?? log.activeSubjects[0]
        self.settings = settings
        self.log = log
        diary = DiaryNotes(directory: directory)
        engine = TimerEngine(plan: settings.values.plan, subjectID: subject.id, time: time)
        engine.aim = settings.values.aim.isEmpty ? nil : settings.values.aim
        draft.text = settings.values.aim
        statistics = Statistics(sessions: log.sessions, calendar: Self.calendar(settings.values))

        engine.onSessionLogged = { [weak self] in self?.logged($0) }
        engine.onEvent = { [weak self] in self?.handle($0) }
        engine.mayStartUnattended = { [weak self] in self?.screenIsLocked == false && !Self.macIsLocked }
        hotKeys.onPress = { [weak self] in self?.perform($0) }

        refusedShortcuts = hotKeys.use(settings.values.shortcuts)
        settings.onChange { [weak self] in self?.apply($1, instead: $0) }
        log.$sessions.dropFirst().sink { [weak self] in self?.recount($0) }.store(in: &subscriptions)
        watchSystem()
    }

    private var preferences: Preferences { settings.values }

    // MARK: What's on screen

    /// How the timer is shown right now.
    public var presence: Presence {
        let usual: Presence
        if engine.status == .ready {
            usual = preferences.waitingPresence
        } else {
            usual = engine.phase.isBreak ? preferences.breakPresence : preferences.focusPresence
        }
        let wanted = passingPresence ?? usual
        // There is something to press or to read, which a see-through timer can't offer.
        let needsYou = engine.status == .ready || isWaitingForYou || question != nil
        return wanted == .seeThrough && needsYou ? .mini : wanted
    }

    /// Whether there is anything on screen. The mini timer can keep out of sight until it's
    /// wanted.
    var isShowing: Bool {
        guard overlayIsVisible else { return false }
        let isQuiet = engine.isIdle && justFinished == nil && review == nil && question == nil
        return !(isQuiet && presence == .mini && preferences.miniHidesWhenIdle)
    }

    /// The timer has stopped by itself, and only you can start it again.
    var isWaitingForYou: Bool {
        switch engine.status {
        case .ready: return justFinished != nil
        case .paused(let reason): return reason != .user
        case .running: return false
        }
    }

    var subjectName: String { log.name(of: engine.subjectID) }
    var breakName: String { engine.phase == .longBreak ? "Long break" : "Short break" }

    public var faceState: FaceState {
        let isBreak = engine.phase.isBreak
        var state = FaceState()
        state.phase = engine.phase
        state.status = engine.status
        state.isOpenEnded = engine.duration == nil
        state.isOvertime = engine.overtime != nil
        state.countsUp = state.isOpenEnded || (preferences.showsTimeSoFar && !isBreak && engine.status != .ready && !state.isOvertime)
        state.displaySeconds = state.countsUp ? Int(engine.elapsed) : engine.displaySeconds
        state.scaleSeconds = engine.scaleSeconds
        state.drains = isBreak == preferences.fillsUp
        state.inkLevel = preferences.fillsUp ? 1 - engine.inkLevel : engine.inkLevel
        state.blocksDone = engine.blocksDone
        state.blocksPerCycle = engine.plan.takesBreaks && engine.plan.style == .blocks ? engine.plan.blocksBeforeLongBreak : 0
        state.aim = preferences.aim

        switch engine.status {
        case .paused(let reason):
            state.title = "Paused"
            switch reason {
            case .user: state.note = isBreak ? breakName : preferences.aim.isEmpty ? subjectName : preferences.aim
            case .locked: state.note = "The timer stopped when your Mac was locked"
            case .asleep: state.note = "The timer stopped when your Mac went to sleep"
            case .away: state.note = "Nobody touched the Mac for \(preferences.awayMinutes) minutes, so they weren't counted"
            }
        case .ready where justFinished != nil:
            state.title = isBreak ? breakName : subjectName
            state.note = justFinished == .focus ? "Block finished" : "Your break is over"
        case .ready, .running:
            state.title = isBreak ? breakName : subjectName
            state.note = state.isOvertime ? "Time's up" : todayText
        }
        return state
    }

    func faceStyle(systemIsDark: Bool) -> FaceStyle {
        FaceStyle(theme: settings.theme(systemIsDark: systemIsDark, subject: engine.subjectID), preferences: preferences)
    }

    var secondsToday: TimeInterval { statistics.secondsToday + engine.focusSecondsInProgress }

    /// Everything logged, and the block being timed.
    var sessionsSoFar: [StudySession] { log.sessions + [inProgress].compactMap { $0 } }

    /// The totals with the block being timed counted in.
    var statisticsSoFar: Statistics {
        inProgress == nil ? statistics : Statistics(sessions: sessionsSoFar, calendar: statistics.calendar)
    }

    private func refreshInProgress() {
        var session = engine.unfinishedSession
        if var started = session, let last = started.segments.indices.last {
            // The pages showing it don't need redrawing every second.
            let minutes = (started.segments[last].seconds / 60).rounded(.down)
            started.segments[last].seconds = max(1, minutes * 60)
            session = started
        }
        if session != inProgress { inProgress = session }
    }

    /// Today's goal in seconds, or 0 when there isn't one.
    var goalToday: TimeInterval {
        let weekday = statistics.calendar.calendar.component(.weekday, from: statistics.today)
        return preferences.daysOff.contains(weekday) ? 0 : TimeInterval(preferences.goalMinutes * 60)
    }

    var todayText: String {
        let goal = goalToday, studied = TimeText.amount(secondsToday)
        if goal <= 0 { return "\(studied) today" }
        if secondsToday >= goal { return "\(studied) today, goal reached" }
        return "\(studied) of \(TimeText.amount(goal)) today"
    }

    // MARK: Things you can do

    /// Starts, pauses or resumes. Before a block it may first ask what you're working on.
    public func toggleTimer() {
        noticed()
        if engine.status == .ready, engine.phase == .focus {
            // Whatever is already typed in the field counts as an answer.
            if draft.text != preferences.aim || question != nil {
                question = AimQuestion(startsTimer: true, number: questionsAsked)
                return answer(draft.text)
            }
            if shouldAsk { return ask(thenStart: true) }
        }
        if engine.status == .ready, !overlayIsVisible { showOverlay() }
        engine.toggle()
    }

    public func takeOrSkipBreak() {
        noticed()
        engine.phase.isBreak ? engine.skipBreak() : engine.takeBreak()
    }

    public func addTime() {
        noticed()
        engine.extend(by: TimeInterval(preferences.addMinutes * 60))
        faceChanged()
    }

    public func endSession() {
        noticed()
        engine.end()
    }

    public func showOverlay() {
        overlayIsVisible = true
        refreshOverlay()
    }

    public func hideOverlay() {
        overlayIsVisible = false
        stopAsking()
        refreshOverlay()
    }

    public func toggleOverlay() { overlayIsVisible ? hideOverlay() : showOverlay() }

    /// Changes how the timer is shown, until this block or break is over.
    public func show(as presence: Presence) {
        noticed()
        passingPresence = presence
        showOverlay()
    }

    public func toggleMini() { show(as: overlayIsVisible && presence == .mini ? .cover : .mini) }

    public func toggleSeeThrough() {
        show(as: overlayIsVisible && presence == .seeThrough ? .mini : .seeThrough)
    }

    func perform(_ action: MiniAction) {
        noticed()
        switch action {
        case .startOrPause: toggleTimer()
        case .controls: hasNews()
        case .aim: ask()
        case .window: openWindow(nil)
        case .diary: openWindow(.diary)
        case .fullScreen: show(as: .cover)
        case .seeThrough: show(as: .seeThrough)
        case .hide: hideOverlay()
        case .nothing: break
        }
    }

    private func perform(_ action: ShortcutAction) {
        switch action {
        case .toggleTimer: toggleTimer()
        case .toggleMini: toggleMini()
        case .toggleSeeThrough: toggleSeeThrough()
        case .toggleOverlay: toggleOverlay()
        case .sayAim: ask()
        case .openDiary: openWindow(.diary)
        case .openWindow: openWindow(nil)
        case .takeBreak: takeOrSkipBreak()
        case .addTime: addTime()
        case .endSession: endSession()
        }
    }

    /// You opened the app again. Bring the timer back if it was hidden, and otherwise open
    /// the window.
    func reopen() {
        if overlayIsVisible, isShowing { openWindow(nil) } else { showOverlay() }
    }

    public func choose(subject id: UUID) {
        engine.subjectID = id
        settings.subjectID = id
        refreshInProgress()
        faceChanged()
    }

    func addAndChooseSubject(named name: String) {
        if let subject = log.addSubject(named: name) { choose(subject: subject.id) }
    }

    func removeSubject(_ id: UUID) {
        log.removeSubject(id)
        if log.subject(engine.subjectID)?.isArchived != false, let next = log.activeSubjects.first {
            choose(subject: next.id)
        }
    }

    /// Logs the block being timed and writes everything to disk.
    public func prepareToQuit() {
        engine.end()
        settings.saveNow()
        diary.saveNow()
    }

    // MARK: What you're working on

    private var shouldAsk: Bool {
        switch preferences.asksForAim {
        case .everyBlock: return true
        case .whenEmpty: return preferences.aim.isEmpty
        case .never: return preferences.needsAim && preferences.aim.isEmpty
        }
    }

    private var questionsAsked = 0

    /// Puts the question up, in whichever form the timer has.
    func ask(thenStart: Bool = false) {
        noticed()
        questionsAsked += 1
        question = AimQuestion(startsTimer: thenStart, number: questionsAsked)
        showOverlay()
    }

    /// Your answer. Leaving it empty is fine too, unless you've said it isn't.
    func answer(_ text: String) {
        let aim = Self.tidy(text)
        let starts = question?.startsTimer == true
        if starts, preferences.needsAim, aim.isEmpty { return ask(thenStart: true) }
        settings.aim = aim
        draft.text = aim
        question = nil
        if starts, engine.status == .ready {
            showOverlay()
            engine.start()
        } else {
            refreshOverlay()
        }
    }

    func stopAsking() {
        guard question != nil else { return }
        question = nil
        draft.text = preferences.aim
        refreshOverlay()
    }

    /// Changes the phrase without asking anything.
    func setAim(_ text: String) { settings.aim = Self.tidy(text) }

    /// One line, and short enough to stay a phrase.
    private static func tidy(_ text: String) -> String {
        String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(140))
    }

    /// Picks something you worked on before up again.
    func workAgain(on aim: String?, subject: UUID) {
        if log.subject(subject)?.isArchived == false { choose(subject: subject) }
        settings.aim = aim ?? ""
        if overlayIsVisible { hasNews() }
    }

    /// How it went with what you set out to do.
    func report(_ outcome: Outcome) {
        noticed()
        guard let review else { return }
        log.setOutcome(outcome, of: review.session)
        self.review = nil
        // Done with that, so the next block starts with a clean slate.
        if outcome == .done || !preferences.keepsUnfinishedAim, preferences.aim == review.aim { settings.aim = "" }
        refreshOverlay()
    }

    func dismissReview() {
        noticed()
        review = nil
        refreshOverlay()
    }

    private func logged(_ session: StudySession) {
        log.add(session)
        log.saveUnfinished(nil)
        if preferences.asksHowItWent, let aim = session.aim { review = Review(session: session.id, aim: aim) }
    }

    // MARK: Reacting to changes

    private func apply(_ new: Preferences, instead old: Preferences) {
        if engine.plan != new.plan { engine.plan = new.plan }
        if new.aim != old.aim {
            engine.aim = new.aim.isEmpty ? nil : new.aim
            draft.text = new.aim
        }
        if new.dayStartHour != old.dayStartHour || new.weekStart != old.weekStart { recount(log.sessions) }
        if new.shortcuts != old.shortcuts, !shortcutsArePaused { refusedShortcuts = hotKeys.use(new.shortcuts) }
        if new.keepsDisplayAwake != old.keepsDisplayAwake { updateActivity() }
        refreshInProgress()
        refreshOverlay()
    }

    /// Lets go of the shortcuts while a new one is being typed in Settings.
    var shortcutsArePaused = false {
        didSet {
            guard shortcutsArePaused != oldValue else { return }
            refusedShortcuts = hotKeys.use(shortcutsArePaused ? [:] : preferences.shortcuts)
        }
    }

    private func recount(_ sessions: [StudySession]) {
        statistics = Statistics(sessions: sessions, calendar: Self.calendar(preferences))
    }

    private static func calendar(_ preferences: Preferences) -> StudyCalendar {
        var calendar = Calendar.current
        if preferences.weekStart > 0 { calendar.firstWeekday = preferences.weekStart }
        return StudyCalendar(calendar: calendar, dayStartHour: preferences.dayStartHour)
    }

    /// Moves "today" on once the day has turned.
    func refreshDay() {
        if statistics.calendar.day(containing: Date()) != statistics.today { recount(log.sessions) }
    }

    private func handle(_ event: TimerEngine.Event) {
        disturbedAt = Date()
        switch event {
        case .started(let phase):
            justFinished = nil
            question = nil
            remindersGiven = 0
            if phase == .focus {
                // Starting the next block without answering is an answer of sorts.
                if !preferences.plan.startsFocusAutomatically { review = nil }
                Sounds.play(preferences.startSound, volume: preferences.volume)
            } else {
                passingPresence = nil
            }
        case .resumed:
            break
        case .paused:
            log.saveUnfinished(engine.unfinishedSession)
        case .nearlyDone:
            Sounds.play(preferences.warningSound, volume: preferences.volume)
            newsIsDue = true
        case .timeIsUp:
            announceEnd(preferences.focusEndSound)
        case .finished(let phase):
            passingPresence = nil
            justFinished = phase
            announceEnd(phase.isBreak ? preferences.breakEndSound : preferences.focusEndSound)
        case .ended:
            log.saveUnfinished(nil)
            passingPresence = nil
            justFinished = nil
            newsIsDue = review != nil
        }
        refreshDay()
        // The engine may be about to start the next phase; wait for it to settle.
        DispatchQueue.main.async { [weak self] in self?.settle() }
    }

    private func announceEnd(_ sound: String) {
        Sounds.play(sound, volume: preferences.volume)
        if preferences.comesBackAtEnd { overlayIsVisible = true }
        newsIsDue = preferences.opensControlsAtEnd
        nagging?.invalidate()
        guard preferences.repeatsEndSound else { return }
        nagging = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Sounds.play(sound, volume: self.preferences.volume)
            }
        }
    }

    /// You're clearly there, so there's no need to go on calling you.
    func noticed() {
        nagging?.invalidate()
        nagging = nil
    }

    /// Catches everything up once the engine has stopped changing.
    private func settle() {
        updateActivity()
        refreshInProgress()
        refreshOverlay()
        if newsIsDue {
            newsIsDue = false
            hasNews()
        }
    }

    private func refreshOverlay() {
        updateTicker()
        overlayChanged()
        faceChanged()
    }

    /// Once a second is enough, unless the ink has so far to go that it would visibly jump.
    private var tickInterval: TimeInterval {
        guard overlayIsVisible else { return 1 }
        let height = presence == .mini ? preferences.miniSize : NSScreen.screens.map(\.frame.height).max() ?? 1000
        let pointsPerSecond = height / engine.scaleSeconds
        return pointsPerSecond < 1 ? 1 : pointsPerSecond < 2 ? 0.5 : 0.25
    }

    private func updateTicker() {
        ticker?.invalidate()
        ticker = nil
        guard engine.status == .running else { return }
        let interval = tickInterval
        // Aim just past each whole second, so the numbers change right on time.
        let wait = interval - engine.elapsedNow.truncatingRemainder(dividingBy: interval) + 0.004
        let timer = Timer(timeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.03
        // Common modes keep it going while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        engine.tick()
        updateTicker()
        refreshInProgress()
        faceChanged()
        guard engine.phase == .focus, engine.status == .running else { return }
        remindIfDue()
        let now = Date()
        if now.timeIntervalSince(lastUnfinishedSave) >= 15 {
            lastUnfinishedSave = now
            log.saveUnfinished(engine.unfinishedSession)
            refreshDay()
            if preferences.pausesWhenLocked, Self.macIsLocked { engine.pause(.locked) } // In case the notification never came.
            checkForAbsence()
        }
    }

    private func remindIfDue() {
        guard preferences.aimReminderMinutes > 0, !preferences.aim.isEmpty else { return }
        let due = Int(engine.elapsed / TimeInterval(preferences.aimReminderMinutes * 60))
        guard due > remindersGiven else { return }
        remindersGiven = due
        hasNews()
    }

    private static var macIsLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    // MARK: The Mac itself

    private func checkForAbsence() {
        guard preferences.pausesWhenAway, let anyInput = CGEventType(rawValue: ~0) else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        if idle >= TimeInterval(preferences.awayMinutes * 60) {
            engine.pauseForAbsence(lasting: idle)
            if engine.status.isPaused { showOverlay() }
        }
    }

    /// Stops macOS dimming the screen or slowing the app down while the timer runs.
    private func updateActivity() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        guard engine.status == .running else { return }
        activity = ProcessInfo.processInfo.beginActivity(
            options: preferences.keepsDisplayAwake ? [.userInitiated, .idleDisplaySleepDisabled] : .userInitiatedAllowingIdleSystemSleep,
            reason: "Study timer running"
        )
    }

    private func watchSystem() {
        let pause: (PauseReason) -> Void = { [weak self] reason in
            guard let self, settings.values.pausesWhenLocked, engine.phase == .focus, engine.status == .running else { return }
            engine.pause(reason)
            if engine.status.isPaused { showOverlay() }
        }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
            .sink { _ in pause(.asleep) }.store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in self?.engine.tick(); self?.refreshDay() }.store(in: &subscriptions)
        DistributedNotificationCenter.default().publisher(for: .init("com.apple.screenIsLocked"))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.screenIsLocked = true; pause(.locked) }.store(in: &subscriptions)
        DistributedNotificationCenter.default().publisher(for: .init("com.apple.screenIsUnlocked"))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.screenIsLocked = false; self?.refreshDay() }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.refreshOverlay() }.store(in: &subscriptions)
    }
}
