import AppKit
import InkwellCore
import SwiftUI

/// Every setting there is, by page. To add one, give it a default in `Preferences` and a
/// line here; the search finds it by itself.
@MainActor
struct SettingsCatalogue {
    let model: AppModel
    private var settings: SettingsStore { model.settings }

    func results(for search: String) -> [SettingSection] {
        SettingsPage.allCases.compactMap { page in
            let sections = sections(on: page)
            // Looking for "breaks" should also bring up whatever is in a section about them.
            let rows = page.name.localizedStandardContains(search) ? sections.flatMap(\.rows) : sections.flatMap { section in
                section.rows.filter { $0.matches(search) || section.title.localizedStandardContains(search) }
            }
            return rows.isEmpty ? nil : SettingSection(title: page.name, rows: rows)
        }
    }

    func sections(on page: SettingsPage) -> [SettingSection] {
        switch page {
        case .timer: return timer
        case .aim: return aim
        case .mini: return mini
        case .screen: return screen
        case .look: return look
        case .diary: return diary
        case .graph: return graph
        case .subjects: return [SettingSection(note: "Click a dot to give a subject an ink of its own. Removing a subject takes it off the menus, but time you've logged under it stays in your graph and diary.", rows: [custom("Subjects", "add remove rename own ink colour", SubjectList(model: model))])]
        case .sounds: return sounds
        case .shortcuts: return shortcuts
        case .general: return general
        }
    }

    // MARK: Pages

    private var timer: [SettingSection] {
        let isBlocks: (SettingsStore) -> Bool = { $0.plan.style == .blocks }
        let breaks: (SettingsStore) -> Bool = { $0.plan.takesBreaks }
        return [
            SettingSection(title: "Focus and breaks", rows: [
                custom("Count", "style stopwatch up down pomodoro", ListSetting(settings: settings, title: "Count", path: \.plan.style, choices: [(.blocks, "Down to a break"), (.openEnded, "Up until I stop")]), resets: [back(\.plan.style)]),
                minutes("Focus for", \.plan.focus, 1...600, "length block", when: isBlocks),
                toggle("Take breaks", \.plan.takesBreaks),
                minutes("Short break", \.plan.shortBreak, 1...240, when: breaks),
                minutes("Long break", \.plan.longBreak, 1...240, when: breaks),
                number("Long break after", \.plan.blocksBeforeLongBreak, 1...24, unit: "blocks", when: breaks),
                toggle("Start breaks by themselves", \.plan.startsBreaksAutomatically, "automatic", when: breaks),
                toggle("Start the next block by itself", \.plan.startsFocusAutomatically, "automatic", when: isBlocks),
                toggle("Keep counting when time is up", \.plan.goesIntoOvertime, "overtime flow", hint: "The extra minutes count, and your break waits until you take it.", when: isBlocks),
                custom("Tell me before the end", "warning alert reminder", ListSetting(settings: settings, title: "Tell me before the end", path: \.plan.warning, choices: [
                    (0, "Never"), (30, "30 seconds before"), (60, "1 minute before"), (120, "2 minutes before"), (180, "3 minutes before"), (300, "5 minutes before"), (600, "10 minutes before"),
                ]), resets: [back(\.plan.warning)], when: isBlocks),
                toggle("Show time spent instead of time left", \.showsTimeSoFar, "elapsed remaining count up", when: isBlocks),
                number("Add time adds", \.addMinutes, 1...60, words: "extend"),
            ]),
            SettingSection(title: "Lengths on the menu", rows: [custom("Lengths on the menu", "presets focus break", PresetList(settings: settings), resets: [back(\.presets)])]),
            SettingSection(title: "Your day", note: "Study after midnight but before the new day starts counts towards the day before. A day off never breaks a run of days.", rows: [
                custom("Daily goal", "target hours", GoalSetting(settings: settings), resets: [back(\.goalMinutes)]),
                custom("A new day starts at", "midnight hour", ListSetting(settings: settings, title: "A new day starts at", path: \.dayStartHour, choices: (0..<13).map { ($0, Self.hour($0)) }), resets: [back(\.dayStartHour)]),
                custom("Days off", "weekend streak rest", DaysOffSetting(settings: settings), resets: [back(\.daysOff)]),
            ]),
            SettingSection(title: "Stepping away", note: "Minutes away from the Mac aren't counted. Leave that off if you study from paper.", rows: [
                toggle("Pause when the Mac locks or sleeps", \.pausesWhenLocked),
                toggle("Pause when nobody touches the Mac", \.pausesWhenAway, "idle away"),
                number("Wait for", \.awayMinutes, 1...60, words: "idle away", when: { $0.pausesWhenAway }),
                toggle("Keep the screen awake while timing", \.keepsDisplayAwake, "sleep dim"),
            ]),
        ]
    }

    private var aim: [SettingSection] {
        [
            SettingSection(title: "Asking", rows: [
                choice("Ask me", \.asksForAim, "phrase question"),
                toggle("Don't start until I've answered", \.needsAim, "require strict"),
                custom("The question", "wording prompt", TextSetting(settings: settings, title: "The question", path: \.aimQuestion, fallback: Preferences().aimQuestion), resets: [back(\.aimQuestion)]),
            ]),
            SettingSection(title: "Holding you to it", rows: [
                toggle("Ask how it went after each block", \.asksHowItWent, "check in accountable done"),
                toggle("Keep it for the next block until it's done", \.keepsUnfinishedAim, "carry over"),
                custom("Remind me while I focus", "nudge accountable", ListSetting(settings: settings, title: "Remind me while I focus", path: \.aimReminderMinutes, choices: [(0, "Never")] + [5, 10, 15, 20, 30, 45].map { ($0, "Every \($0) minutes") }), resets: [back(\.aimReminderMinutes)]),
            ]),
            SettingSection(title: "Showing it", rows: [
                choice("Beside the mini timer", \.aimLabel, "phrase label", segmented: true),
                toggle("On the full-screen timer", \.showsAimFullScreen),
            ]),
        ]
    }

    private var mini: [SettingSection] {
        let settings = settings
        return [
            SettingSection(title: "Size and shape", rows: [
                slider("Size", \.miniSize, Preferences.miniSizes, "Tiny", "Huge", home: 88, words: "small big fingertip", describe: { MiniSize.describe($0, on: NSScreen.holding(settings.miniPlace)) }),
                slider("Width", \.miniWidth, 1...3, "Even", "Wide", home: 1),
                slider("Corners", \.miniRoundness, 0...0.5, "Square", "Round", home: 0.27, words: "radius circle"),
                choice("Filled with", \.miniFill, "ink ring progress", segmented: true),
                slider("Rim", \.miniRim, 0...4, "None", "Thick", home: 1, words: "border ring thickness"),
                toggle("Shadow", \.miniHasShadow),
                slider("Strength", \.miniOpacity, 0.1...1, "Faint", "Solid", words: "opacity transparent see through"),
            ]),
            SettingSection(title: "Numbers", note: "It turns solid while you point at it. Colours and numerals come from Look.", rows: [choice("Show", \.miniShows, "minutes seconds percent numbers digits")]),
            SettingSection(title: "Place", note: "You can also drag it anywhere on any display.", rows: [
                custom("Corner", "position bottom top left right", CornerSetting(settings: settings), resets: [back(\.miniPlace)]),
                custom("Distance from the edges", "margin gap", EdgeSetting(settings: settings)),
                toggle("Line it up when I drop it near an edge", \.miniSnaps, "snap"),
                toggle("Lock it in place", \.miniIsLocked, "drag move"),
                choice("Keep it", \.miniLayer, "front behind on top level", segmented: true),
                toggle("Show it on every desktop", \.miniOnEverySpace, "spaces"),
                toggle("Show it over full-screen apps", \.miniOverFullScreen),
                toggle("Hide it when nothing is being timed", \.miniHidesWhenIdle, "idle"),
            ]),
            SettingSection(title: "Using it", rows: [
                choice("Click", \.miniClick, "action press"),
                choice("Option-click", \.miniOptionClick, "action press alt"),
                choice("When I point at it", \.miniPointing, "hover controls"),
                slider("Open the controls after", \.miniOpensAfter, 0...1.5, "At once", "1.5 s", words: "hover delay", when: { $0.miniPointing == .controls }, describe: { $0 < 0.03 ? "At once" : String(format: "%.1f seconds", $0) }),
                custom("Buttons beside it", "controls plate", ChecklistSetting(settings: settings, title: "Buttons beside it", path: \.plateButtons), resets: [back(\.plateButtons)]),
            ]),
        ]
    }

    private var screen: [SettingSection] {
        [
            SettingSection(title: "Which timer shows", note: "See-through is a light tint you can click and type through. Switching by hand lasts until that block or break is over.", rows: [
                choice("While I focus", \.focusPresence, "mini see-through full screen", segmented: true),
                choice("On breaks", \.breakPresence, "mini see-through full screen", segmented: true),
                custom("Before I start", "waiting ready", ChoiceSetting(settings: settings, title: "Before I start", path: \.waitingPresence, choices: [.mini, .cover], isSegmented: true), resets: [back(\.waitingPresence)]),
            ]),
            SettingSection(title: "Full screen", rows: [
                choice("Show on", \.displays, "monitor display", segmented: true),
                slider("Strength", \.coverStrength, 0.4...1, "Faint", "Solid", words: "opacity transparent"),
                choice("Numbers", \.numerals, "minutes seconds", segmented: true),
                slider("Size of the numbers", \.numeralSize, 0.3...1.4, "Small", "Huge", home: 1),
                toggle("Exact time beside the ink", \.showsReading, when: { $0.numerals == .minutes }),
                toggle("Ruler", \.showsScale, "scale marks"),
                choice("Ruler side", \.scaleEdge, segmented: true, when: { $0.showsScale }),
                toggle("Subject", \.showsSubject),
                toggle("Today's total", \.showsToday),
                toggle("Blocks until a long break", \.showsBlocks, "dots"),
                toggle("Clock", \.showsClock, "time of day"),
                choice("Esc", \.escape, "escape key close"),
                slider("Buttons fade after", \.controlsLinger, 1...15, "1 s", "15 s", home: 3, describe: { "\(Int($0.rounded())) seconds" }),
            ]),
            SettingSection(title: "See-through", rows: [
                slider("Tint", \.tintStrength, 0.03...0.5, "Faint", "Strong", home: 0.14, words: "opacity"),
                choice("Time label", \.labelPlace, "position"),
            ]),
        ]
    }

    private var look: [SettingSection] {
        [
            SettingSection(title: "Looks", rows: [custom("Looks", "theme preset save", LookShelf(settings: settings))]),
            SettingSection(title: "Ink", note: "Very pale colours are darkened a little, so what's written on them stays readable.", rows: [
                custom("Ink", "colour color", InkSetting(settings: settings, title: "Ink", path: \.ink), resets: [back(\.ink)]),
                custom("Breaks", "colour color", BreakInkSetting(settings: settings), resets: [back(\.breakInk)]),
                custom("While I focus, the ink", "drain fill direction", ListSetting(settings: settings, title: "While I focus, the ink", path: \.fillsUp, choices: [(false, "Runs out"), (true, "Fills up")]), resets: [back(\.fillsUp)]),
            ]),
            SettingSection(title: "Paper", rows: [custom("Paper", "background colour color dark light mode", PaperSetting(settings: settings), resets: [back(\.paper)])]),
            SettingSection(title: "Numerals", rows: [custom("Numerals", "font typeface digits", TypefaceSetting(settings: settings), resets: [back(\.typeface)])]),
            SettingSection(title: "Movement", note: "Reduce Motion in System Settings turns all of this off.", rows: [
                choice("Animations", \.pace, "speed slow fast motion", segmented: true),
                slider("Waves", \.waves, 0...2.5, "Flat", "Stormy", home: 1, words: "ripple", when: { $0.pace != .off }),
            ]),
        ]
    }

    private var diary: [SettingSection] {
        [
            SettingSection(title: "The book", rows: [
                choice("Paper", \.diaryPattern, "lines ruled squared dotted grid", segmented: true),
                custom("Cover", "colour color", InkSetting(settings: settings, title: "Cover", path: \.diaryCover), resets: [back(\.diaryCover)]),
            ]),
            SettingSection(title: "Handwriting", rows: [
                custom("Handwriting", "font typeface", HandSetting(settings: settings), resets: [back(\.diaryHand)]),
                slider("Size", \.diaryTextSize, 0.75...1.5, "Small", "Large", home: 1),
            ]),
            SettingSection(title: "Turning pages", note: "Click or drag the edge of a page, swipe with two fingers, or use the arrow keys.", rows: [
                choice("Pages turn", \.diaryTurn, "flip animation", segmented: true),
                choice("Speed", \.diaryTurnPace, "slow fast flip", segmented: true, when: { $0.diaryTurn != .jump }),
                custom("Sound", "flip rustle", SoundSetting(settings: settings, title: "Sound", path: \.pageSound), resets: [back(\.pageSound)]),
            ]),
            SettingSection(title: "On the page", rows: [
                toggle("When I started", \.diaryShowsTimes, "times"),
                toggle("Subjects", \.diaryShowsSubjects),
                toggle("How long it took", \.diaryShowsLengths, "length duration"),
                toggle("How it went", \.diaryShowsOutcomes, "outcome done tick"),
                toggle("The day drawn as a line", \.diaryShowsTimeline, "timeline"),
                toggle("Pages for days without study", \.diaryShowsEmptyDays, "empty blank"),
            ]),
        ]
    }

    private var graph: [SettingSection] {
        [SettingSection(note: "Give your subjects an ink each under Subjects, and the bars show how the time was shared out.", rows: [
            toggle("Daily goal as a line", \.graphShowsGoal, "target"),
            toggle("Subjects in their own inks", \.graphUsesSubjectInks, "colour color stack split"),
            custom("Weeks start on", "monday sunday first day", ListSetting(settings: settings, title: "Weeks start on", path: \.weekStart, choices: [(0, "Same as the Mac")] + [2, 1, 7].map { ($0, Calendar.current.standaloneWeekdaySymbols[$0 - 1]) }), resets: [back(\.weekStart)]),
        ])]
    }

    private var sounds: [SettingSection] {
        [SettingSection(note: "Your own sounds show up here once you put them in the Sounds folder of your Library.", rows: [
            sound("When a block starts", \.startSound),
            sound("Before the end", \.warningSound),
            sound("When a block ends", \.focusEndSound),
            sound("When a break ends", \.breakEndSound),
            custom("Volume", "loud quiet", VolumeSetting(settings: settings), resets: [back(\.volume)]),
            toggle("Repeat until I notice", \.repeatsEndSound, "nag alarm", hint: "Plays the last sound again every 20 seconds."),
        ])]
    }

    private var shortcuts: [SettingSection] {
        [SettingSection(note: "These work in every app. Click one, then press the keys you want.", rows: ShortcutAction.allCases.map { action in
            custom(action.name, "shortcut keyboard hotkey", ShortcutSetting(model: model, action: action), resets: [{ $0.shortcuts[action] = Shortcut.starters[action] }])
        })]
    }

    private var general: [SettingSection] {
        [
            SettingSection(title: "Menu bar", rows: [choice("Show", \.menuBar, "menu bar icon time")]),
            SettingSection(title: "Opening", rows: [
                toggle("Show the timer when Inkwell opens", \.showsTimerAtLaunch, "launch start"),
                custom("Open Inkwell when I log in", "launch start login", LoginSetting()),
            ]),
            SettingSection(title: "When time is up", rows: [
                toggle("Bring the timer back if it's hidden", \.comesBackAtEnd),
                toggle("Open the controls beside the mini timer", \.opensControlsAtEnd),
            ]),
            SettingSection(title: "Your data", note: "Everything stays on this Mac, in files you can read, copy or back up.", rows: [
                custom("Study log and diary", "export csv text finder folder file backup", DataSetting(model: model)),
                custom("Settings", "export import reset default backup", SettingsFileSetting(settings: settings)),
            ]),
        ]
    }

    // MARK: Kinds of line

    private typealias Condition = @MainActor (SettingsStore) -> Bool

    private typealias Reset = (inout Preferences) -> Void

    private func custom<Content: View>(_ title: String, _ words: String = "", _ content: Content, resets: [Reset] = [], when: @escaping Condition = { _ in true }) -> SettingRow {
        SettingRow(title: title, words: words, isShown: when, reset: { preferences in resets.forEach { $0(&preferences) } }, content: AnyView(content))
    }

    private func back<Value>(_ path: WritableKeyPath<Preferences, Value>) -> Reset { { $0[keyPath: path] = Preferences()[keyPath: path] } }

    private func toggle(_ title: String, _ path: WritableKeyPath<Preferences, Bool>, _ words: String = "", hint: String = "", when: @escaping Condition = { _ in true }) -> SettingRow {
        custom(title, words + " " + hint, ToggleSetting(settings: settings, title: title, path: path, hint: hint), resets: [back(path)], when: when)
    }

    private func choice<Value: Choice>(_ title: String, _ path: WritableKeyPath<Preferences, Value>, _ words: String = "", segmented: Bool = false, when: @escaping Condition = { _ in true }) -> SettingRow {
        custom(title, words + " " + Value.allCases.map(\.name).joined(separator: " "), ChoiceSetting(settings: settings, title: title, path: path, isSegmented: segmented), resets: [back(path)], when: when)
    }

    private func slider(
        _ title: String, _ path: WritableKeyPath<Preferences, Double>, _ range: ClosedRange<Double>, _ low: String, _ high: String,
        home: Double? = nil, words: String = "", when: @escaping Condition = { _ in true }, describe: ((Double) -> String)? = nil
    ) -> SettingRow {
        custom(title, words, SliderSetting(settings: settings, title: title, path: path, range: range, low: low, high: high, home: home, describe: describe), resets: [back(path)], when: when)
    }

    private func number(_ title: String, _ path: WritableKeyPath<Preferences, Int>, _ range: ClosedRange<Int>, unit: String = "min", words: String = "", when: @escaping Condition = { _ in true }) -> SettingRow {
        custom(title, words, NumberSetting(settings: settings, title: title, path: path, range: range, unit: unit), resets: [back(path)], when: when)
    }

    private func minutes(_ title: String, _ path: WritableKeyPath<Preferences, TimeInterval>, _ range: ClosedRange<Int>, _ words: String = "", when: @escaping Condition = { _ in true }) -> SettingRow {
        custom(title, words, MinutesSetting(settings: settings, title: title, path: path, range: range), resets: [back(path)], when: when)
    }

    private func sound(_ title: String, _ path: WritableKeyPath<Preferences, String>) -> SettingRow {
        custom(title, "sound alert", SoundSetting(settings: settings, title: title, path: path), resets: [back(path)])
    }

    private static func hour(_ hour: Int) -> String {
        if hour == 0 { return "Midnight" }
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}
