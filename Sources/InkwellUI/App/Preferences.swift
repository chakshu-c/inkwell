import Foundation
import InkwellCore

/// Everything you can change in Settings, with the values the app starts out with.
/// To change a default, change it here.
public struct Preferences: Codable, Equatable, Sendable {
    // MARK: Timer

    public var plan = TimerPlan()
    /// What the length menus offer.
    public var presets = LengthPreset.starters
    /// Minutes added by the Add button.
    public var addMinutes = 5
    /// Shows a block's time so far instead of the time left.
    public var showsTimeSoFar = false
    public var pausesWhenLocked = true
    public var pausesWhenAway = false
    public var awayMinutes = 5
    public var keepsDisplayAwake = true

    // MARK: Your day

    /// 0 turns the goal off.
    public var goalMinutes = 120
    public var dayStartHour = 4
    /// Weekday numbers, with Sunday as 1. A day off never breaks a run of days.
    public var daysOff: Set<Int> = []
    /// 0 is whatever the Mac is set to.
    public var weekStart = 0

    // MARK: What you're working on

    /// The phrase itself. Empty until you've said.
    public var aim = ""
    public var subjectID: UUID?
    public var aimQuestion = "What are you working on?"
    public var asksForAim = AimAsk.whenEmpty
    /// Won't start until something has been typed.
    public var needsAim = false
    public var asksHowItWent = true
    /// Keeps the phrase for the next block until you say it's done.
    public var keepsUnfinishedAim = true
    /// Shows the phrase again every so many minutes. 0 never does.
    public var aimReminderMinutes = 0
    public var aimLabel = AimLabel.pointing
    public var showsAimFullScreen = true

    // MARK: Which form it takes

    public var focusPresence = Presence.mini
    public var breakPresence = Presence.mini
    /// While it waits to be started. See-through has nothing to press, so it isn't offered.
    public var waitingPresence = Presence.mini
    public var showsTimerAtLaunch = true
    /// Opens the controls beside the mini timer when a block or break is over.
    public var opensControlsAtEnd = true
    public var comesBackAtEnd = true

    // MARK: Mini timer

    /// Height in points. 88 is about a fingertip on a MacBook.
    public var miniSize = 88.0
    public static let miniSizes = 24.0...240.0
    /// Width as a share of the height.
    public var miniWidth = 1.0
    /// Corner radius as a share of the height: 0 is square, a half is round.
    public var miniRoundness = 0.27
    public var miniFill = MiniFill.well
    public var miniShows = MiniReading.minutes
    /// Thickness of the rim, or of the ring.
    public var miniRim = 1.0
    public var miniHasShadow = true
    public var miniOpacity = 1.0
    public var miniPlace = MiniPlace()
    /// Tidies itself into line when dropped near an edge.
    public var miniSnaps = true
    public var miniIsLocked = false
    public var miniLayer = MiniLayer.front
    public var miniOnEverySpace = true
    public var miniOverFullScreen = true
    public var miniHidesWhenIdle = false
    public var miniClick = MiniAction.startOrPause
    public var miniOptionClick = MiniAction.fullScreen
    public var miniPointing = MiniPointing.controls
    /// Seconds of pointing before the controls open.
    public var miniOpensAfter = 0.05
    public var plateButtons: Set<PlateButton> = [.takeBreak, .window, .fullScreen]

    // MARK: Full screen and see-through

    public var displays = DisplayChoice.all
    public var coverStrength = 1.0
    public var tintStrength = 0.14
    public var labelPlace = LabelPlace.onTheInk
    public var numerals = NumeralStyle.minutes
    public var numeralSize = 1.0
    public var showsReading = true
    public var showsScale = true
    public var showsSubject = true
    public var showsToday = true
    public var showsBlocks = true
    public var showsClock = true
    public var scaleEdge = ScreenEdge.left
    public var escape = EscapeAction.mini
    /// Seconds before the buttons fade while it counts.
    public var controlsLinger = 3.0

    // MARK: Look

    public var ink = Ink.royalBlue
    /// Nil dilutes the same ink for breaks.
    public var breakInk: Ink?
    /// Inks for particular subjects, by subject ID.
    public var subjectInks: [String: Ink] = [:]
    public var paper = Paper.matchSystem
    public var typeface = Typeface.clarendon
    /// Runs dry while you focus, or fills up instead.
    public var fillsUp = false
    public var pace = Pace.normal
    /// Height of the waves. 0 keeps the ink flat.
    public var waves = 1.0
    public var savedLooks: [Look] = []

    // MARK: Diary

    public var diaryPattern = PagePattern.ruled
    /// A font family.
    public var diaryHand = "Bradley Hand"
    public var diaryTextSize = 1.0
    public var diaryCover = Ink.oxblood
    public var diaryTurn = PageTurn.paper
    public var diaryTurnPace = Pace.normal
    public var diaryShowsEmptyDays = false
    public var diaryShowsTimes = true
    public var diaryShowsSubjects = true
    public var diaryShowsLengths = true
    public var diaryShowsOutcomes = true
    public var diaryShowsTimeline = true

    // MARK: Graph

    /// The one you looked at last.
    public var graphRange = StatsRange.week
    public var graphShowsGoal = true
    /// Splits the bars up by subject, for the ones with an ink of their own.
    public var graphUsesSubjectInks = true

    // MARK: Sound

    public var startSound = ""
    public var warningSound = "Tink"
    public var focusEndSound = "Glass"
    public var breakEndSound = "Bottle"
    public var pageSound = ""
    public var volume = 0.6
    /// Plays the last sound again every 20 seconds until you do something about it.
    public var repeatsEndSound = false

    // MARK: Mac

    public var shortcuts = Shortcut.starters
    public var menuBar = MenuBarStyle.iconAndTime

    public init() {}
}

/// One line of the length menus. Zero minutes of focus counts up until you stop.
public struct LengthPreset: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var focus: Int
    public var short: Int
    public var long: Int

    public init(id: UUID = UUID(), focus: Int, short: Int, long: Int) {
        self.id = id
        self.focus = focus
        self.short = short
        self.long = long
    }

    public static let starters = [(25, 5, 15), (50, 10, 20), (90, 20, 30), (0, 5, 15)].enumerated().map { index, minutes in
        LengthPreset(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, UInt8(index + 1))), focus: minutes.0, short: minutes.1, long: minutes.2)
    }

    public var name: String { focus == 0 ? "Count up until I stop" : "\(focus) min focus, \(short) min break" }

    func apply(to plan: inout TimerPlan) {
        plan.style = focus == 0 ? .openEnded : .blocks
        plan.shortBreak = TimeInterval(short * 60)
        plan.longBreak = TimeInterval(long * 60)
        if focus > 0 { plan.focus = TimeInterval(focus * 60) }
    }

    func matches(_ plan: TimerPlan) -> Bool {
        guard plan.style == .blocks else { return focus == 0 }
        return focus > 0 && plan.focus == TimeInterval(focus * 60) && plan.shortBreak == TimeInterval(short * 60)
    }

    static func describe(_ plan: TimerPlan) -> String {
        guard plan.style == .blocks else { return "Count up" }
        let focus = "\(TimeText.amount(plan.focus)) focus"
        return plan.takesBreaks ? "\(focus), \(TimeText.amount(plan.shortBreak)) break" : focus
    }
}

/// The settings that are only about looks, so they can be saved and swapped together.
public struct Look: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var name: String
    public var ink: Ink
    public var breakInk: Ink?
    public var paper: Paper
    public var typeface: Typeface
    public var miniFill: MiniFill
    public var miniRoundness: Double
    public var miniRim: Double

    public var id: String { name }

    public static let ready = [
        Look(name: "Fountain pen", ink: .royalBlue, paper: .matchSystem, typeface: .clarendon),
        Look(name: "Red pen", ink: .oxblood, paper: .light, typeface: .typewriter, miniRoundness: 0.1),
        Look(name: "Blackboard", ink: Ink(rawValue: "#2F6B52"), paper: Paper(rawValue: "#1E2A26"), typeface: Typeface(rawValue: "Chalkduster"), miniRoundness: 0.12),
        Look(name: "Night train", ink: Ink(rawValue: "blueBlack"), breakInk: Ink(rawValue: "rust"), paper: .dark, typeface: .condensed, miniFill: .ring, miniRoundness: 0.5, miniRim: 1.6),
        Look(name: "Postcard", ink: Ink(rawValue: "turquoise"), breakInk: Ink(rawValue: "raspberry"), paper: Paper(rawValue: "#F6E7D8"), typeface: .rounded, miniRoundness: 0.5),
        Look(name: "Plain", ink: Ink(rawValue: "black"), paper: .light, typeface: .plain, miniFill: .ring, miniRoundness: 0.5),
    ]

    public init(name: String, ink: Ink, breakInk: Ink? = nil, paper: Paper, typeface: Typeface, miniFill: MiniFill = .well, miniRoundness: Double = 0.27, miniRim: Double = 1) {
        self.name = name
        self.ink = ink
        self.breakInk = breakInk
        self.paper = paper
        self.typeface = typeface
        self.miniFill = miniFill
        self.miniRoundness = miniRoundness
        self.miniRim = miniRim
    }

    public init(named name: String, from preferences: Preferences) {
        self.init(
            name: name, ink: preferences.ink, breakInk: preferences.breakInk, paper: preferences.paper, typeface: preferences.typeface,
            miniFill: preferences.miniFill, miniRoundness: preferences.miniRoundness, miniRim: preferences.miniRim
        )
    }

    public func apply(to preferences: inout Preferences) {
        preferences.ink = ink
        preferences.breakInk = breakInk
        preferences.paper = paper
        preferences.typeface = typeface
        preferences.miniFill = miniFill
        preferences.miniRoundness = miniRoundness
        preferences.miniRim = miniRim
    }

    func isSame(as other: Look) -> Bool {
        var other = other
        other.name = name
        return other == self
    }
}

extension Preferences {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    /// Whether this is a settings file at all, however old.
    static func isSettings(_ data: Data) -> Bool {
        guard let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return saved["plan"] is [String: Any] && saved["miniSize"] != nil
    }

    /// Reads saved settings over the defaults, so a setting added in a later version has its
    /// default. If something in the file is damaged, only that falls back.
    static func reading(_ data: Data) -> Preferences {
        guard let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let base = try? encoder.encode(Preferences()),
              var merged = try? JSONSerialization.jsonObject(with: base) as? [String: Any]
        else { return Preferences() }

        func decoded(_ candidate: [String: Any]) -> Preferences? {
            (try? JSONSerialization.data(withJSONObject: candidate)).flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
        }
        /// These have parts of their own that may be missing. The rest are swapped whole.
        let groups: Set = ["plan", "miniPlace"]
        func candidate(_ key: String, _ value: Any) -> [String: Any] {
            var next = merged
            if groups.contains(key), let parts = value as? [String: Any], let known = next[key] as? [String: Any] {
                next[key] = known.merging(parts) { $1 }
            } else {
                next[key] = value
            }
            return next
        }

        var everything = merged
        for (key, value) in saved { everything[key] = candidate(key, value)[key] }
        if let result = decoded(everything) { return result }

        // Something in there is damaged, so go through it one setting at a time.
        var result = Preferences()
        func attempt(_ key: String, _ value: Any) -> Bool {
            let next = candidate(key, value)
            guard let preferences = decoded(next) else { return false }
            (result, merged) = (preferences, next)
            return true
        }
        for (key, value) in saved where !attempt(key, value) {
            guard groups.contains(key), let parts = value as? [String: Any] else { continue }
            for (part, inner) in parts { _ = attempt(key, [part: inner]) }
        }
        return result
    }
}

extension SettingsStore {
    /// The colours to draw with. A view that asks follows the look and nothing else.
    func theme(systemIsDark: Bool, subject: UUID? = nil) -> InkTheme {
        InkTheme(ink: inkUsed(for: subject), breakInk: self.breakInk, paper: self.paper, systemIsDark: systemIsDark)
    }

    func inkUsed(for subject: UUID?) -> Ink { subject.flatMap { self.subjectInks[$0.uuidString] } ?? self.ink }
}
