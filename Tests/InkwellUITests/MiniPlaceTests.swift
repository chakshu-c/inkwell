import Foundation
import Testing
@testable import InkwellUI

@Suite struct MiniPlaceTests {
    let screen = CGRect(x: 0, y: 0, width: 2056, height: 1290)
    let fingertip = CGSize(width: 88, height: 88)

    @Test func startsInTheBottomRightCorner() {
        #expect(MiniPlace().frame(size: fingertip, in: screen) == CGRect(x: 1954, y: 14, width: 88, height: 88))
    }

    @Test(arguments: ScreenCorner.allCases) func fitsInEveryCornerAtEverySize(corner: ScreenCorner) {
        var place = MiniPlace()
        place.move(to: corner)
        for size in [Preferences.miniSizes.lowerBound, 88, Preferences.miniSizes.upperBound] {
            let frame = place.frame(size: CGSize(width: size * 2, height: size), in: screen)
            #expect(screen.contains(frame))
            #expect((frame.midX < screen.midX) == corner.isLeft)
            #expect((frame.midY < screen.midY) == corner.isBottom)
            #expect(MiniPlace.dropped(at: frame, in: screen, display: nil) == place)
        }
    }

    @Test func staysWhereYouDropIt() {
        let spot = CGRect(x: 300, y: 700, width: 88, height: 88)
        #expect(MiniPlace.dropped(at: spot, in: screen, display: nil).frame(size: fingertip, in: screen) == spot)
    }

    @Test func tidiesItselfWhenDroppedNearAnEdge() {
        let roughly = CGRect(x: 1951, y: 3, width: 88, height: 88)
        #expect(MiniPlace.dropped(at: roughly, in: screen, display: nil).isTidily(in: .bottomRight))

        let alongTheLeft = MiniPlace.dropped(at: CGRect(x: 2, y: 500, width: 88, height: 88), in: screen, display: nil)
        #expect(alongTheLeft.frame(size: fingertip, in: screen) == CGRect(x: 14, y: 500, width: 88, height: 88))
    }

    @Test func staysExactlyWhereYouDropItIfYouPreferThat() {
        let roughly = CGRect(x: 1951, y: 3, width: 88, height: 88)
        #expect(MiniPlace.dropped(at: roughly, in: screen, display: nil, snaps: false).frame(size: fingertip, in: screen) == roughly)
    }

    @Test func comesBackFromOffTheEdge() {
        let halfOff = CGRect(x: -40, y: 1260, width: 88, height: 88)
        #expect(MiniPlace.dropped(at: halfOff, in: screen, display: nil).isTidily(in: .topLeft))
    }

    @Test func staysOnASmallerScreen() {
        var place = MiniPlace()
        place.fromSide = 1700
        place.fromTopOrBottom = 1000
        let small = CGRect(x: 0, y: 0, width: 1280, height: 800)
        #expect(small.contains(place.frame(size: CGSize(width: 480, height: 160), in: small)))
    }
}

@MainActor
@Suite struct PreferencesTests {
    private let scratch = ScratchFolder()

    @Test func startsOutSmallInTheBottomRightCorner() {
        let fresh = Preferences()
        #expect(fresh.focusPresence == .mini && fresh.breakPresence == .mini && fresh.waitingPresence == .mini)
        #expect(fresh.miniPlace.isTidily(in: .bottomRight) && fresh.showsTimerAtLaunch)
    }

    @Test func settingsFromAnOlderVersionKeepWorking() {
        let old = Data(#"{"ink":"green","goalMinutes":90,"plan":{"focus":3000}}"#.utf8)
        let read = Preferences.reading(old)
        #expect(read.ink == Ink(rawValue: "green") && read.goalMinutes == 90 && read.plan.focus == 3000)
        #expect(read.plan.shortBreak == Preferences().plan.shortBreak)
        #expect(read.miniSize == 88 && read.miniPlace == MiniPlace())
    }

    @Test func oneDamagedSettingDoesNotLoseTheRest() {
        let damaged = Data(#"{"miniSize":"huge","miniShows":"nonsense","miniOpacity":0.6,"miniPlace":{"corner":"topLeft"}}"#.utf8)
        let read = Preferences.reading(damaged)
        #expect(read.miniSize == 88 && read.miniShows == .minutes && read.miniOpacity == 0.6)
        #expect(read.miniPlace.isTidily(in: .topLeft))
    }

    @Test func surviveBeingSavedAndRead() throws {
        var changed = Preferences()
        changed.miniSize = 41
        changed.miniPlace.move(to: .topRight)
        changed.shortcuts[.toggleMini] = nil
        changed.breakInk = Ink(rawValue: "#9E296B")
        changed.paper = Paper(rawValue: "#F6E7D8")
        changed.typeface = Typeface(rawValue: "Futura")
        changed.presets.removeLast()
        changed.plateButtons = [.diary]
        changed.savedLooks = [Look(named: "Mine", from: changed)]
        changed.daysOff = [1, 7]
        #expect(Preferences.reading(try Preferences.encoder.encode(changed)) == changed)
    }

    @Test func noTwoShortcutsStartOutTheSame() {
        let taken = Preferences().shortcuts.values.map(\.text)
        #expect(taken.count == Shortcut.starters.count && Set(taken).count == taken.count)
    }

    @Test func aLookChangesNothingButTheLook() {
        for look in Look.ready {
            var changed = Preferences()
            changed.goalMinutes = 45
            look.apply(to: &changed)
            #expect(look.isSame(as: Look(named: "Now", from: changed)))
            #expect(changed.goalMinutes == 45 && changed.miniSize == Preferences().miniSize)
        }
    }

    @Test func startingOverKeepsWhatYouMadeYourself() {
        let settings = SettingsStore(directory: scratch.url)
        settings.aim = "Problem set 7"
        settings.miniSize = 200
        settings.savedLooks = [Look(named: "Mine", from: settings.values)]
        settings.startOver()
        #expect(settings.miniSize == 88 && settings.aim == "Problem set 7" && settings.savedLooks.map(\.name) == ["Mine"])
    }

    @Test func onlySettingsFilesCanBeImported() throws {
        #expect(Preferences.isSettings(try Preferences.encoder.encode(Preferences())))
        #expect(!Preferences.isSettings(Data(#"{"sessions":[],"subjects":[]}"#.utf8)))
        #expect(!Preferences.isSettings(Data("oops".utf8)))
    }
}

@MainActor
@Suite struct SettingsCatalogueTests {
    private let scratch = ScratchFolder()
    let model: AppModel

    init() { model = AppModel(directory: scratch.url) }

    /// Whatever can be saved can be changed in Settings, apart from a few things that are
    /// set elsewhere.
    @Test func everySettingHasALineSomewhere() throws {
        var changed = Preferences()
        var reset = Preferences()
        let rows = SettingsPage.allCases.flatMap { SettingsCatalogue(model: model).sections(on: $0) }.flatMap(\.rows)
        func keys(_ preferences: Preferences) throws -> [String: String] {
            let all = try JSONSerialization.jsonObject(with: Preferences.encoder.encode(preferences)) as! [String: Any]
            // Sets come out in any order.
            return all.mapValues { ($0 as? [String]).map { "\($0.sorted())" } ?? "\($0)" }
        }
        // Change everything that has a switch or a number, then let every line put its own back.
        changed = Scrambled.preferences
        reset = changed
        for row in rows { row.reset(&reset) }
        let before = try keys(changed), after = try keys(reset), fresh = try keys(Preferences())
        let elsewhere: Set = ["aim", "subjectID", "subjectInks", "savedLooks", "graphRange"]
        for (key, value) in before where !elsewhere.contains(key) {
            #expect(value != fresh[key], "\(key) wasn't changed by this test")
            #expect(after[key] == fresh[key], "nothing in Settings changes \(key)")
        }
    }

    @Test func titlesAreUniqueSoTheSearchCanListThem() {
        for page in SettingsPage.allCases {
            let titles = SettingsCatalogue(model: model).sections(on: page).flatMap(\.rows).map(\.title)
            #expect(Set(titles).count == titles.count, "\(page) has two lines with the same title: \(titles)")
        }
    }

    @Test func theSearchFindsThingsByOtherWords() {
        func found(_ text: String) -> [String] { SettingsCatalogue(model: model).results(for: text).flatMap(\.rows).map(\.title) }
        #expect(found("streak").contains("Days off"))
        #expect(found("font").contains("Numerals"))
        #expect(found("login").contains("Open Inkwell when I log in"))
        #expect(found("fingertip") == ["Size"])
        #expect(found("zebra").isEmpty)
    }
}

/// Settings with every single thing changed.
private enum Scrambled {
    static let preferences: Preferences = {
        var p = Preferences()
        p.plan.style = .openEnded; p.plan.focus = 60; p.plan.shortBreak = 60; p.plan.longBreak = 60; p.plan.blocksBeforeLongBreak = 2
        p.plan.takesBreaks = false; p.plan.startsBreaksAutomatically = false; p.plan.startsFocusAutomatically = true; p.plan.goesIntoOvertime = true; p.plan.warning = 30
        p.presets = []; p.addMinutes = 9; p.showsTimeSoFar = true; p.pausesWhenLocked = false; p.pausesWhenAway = true; p.awayMinutes = 9; p.keepsDisplayAwake = false
        p.goalMinutes = 0; p.dayStartHour = 0; p.daysOff = [1]; p.weekStart = 3
        p.aimQuestion = "?"; p.asksForAim = .never; p.needsAim = true; p.asksHowItWent = false; p.keepsUnfinishedAim = false; p.aimReminderMinutes = 5; p.aimLabel = .always; p.showsAimFullScreen = false
        p.focusPresence = .cover; p.breakPresence = .cover; p.waitingPresence = .cover; p.showsTimerAtLaunch = false; p.opensControlsAtEnd = false; p.comesBackAtEnd = false
        p.miniSize = 30; p.miniWidth = 2; p.miniRoundness = 0; p.miniFill = .ring; p.miniShows = .percent; p.miniRim = 3; p.miniHasShadow = false; p.miniOpacity = 0.5
        p.miniPlace.move(to: .topLeft, margin: 40); p.miniPlace.display = "another"; p.miniSnaps = false; p.miniIsLocked = true; p.miniLayer = .back; p.miniOnEverySpace = false
        p.miniOverFullScreen = false; p.miniHidesWhenIdle = true; p.miniClick = .nothing; p.miniOptionClick = .nothing; p.miniPointing = .nothing; p.miniOpensAfter = 1; p.plateButtons = []
        p.displays = .main; p.coverStrength = 0.5; p.tintStrength = 0.4; p.labelPlace = .hidden; p.numerals = .minutesAndSeconds; p.numeralSize = 0.5
        p.showsReading = false; p.showsScale = false; p.showsSubject = false; p.showsToday = false; p.showsBlocks = false; p.showsClock = false; p.scaleEdge = .right; p.escape = .hide; p.controlsLinger = 9
        p.ink = .oxblood; p.breakInk = .blueBlack; p.paper = .dark; p.typeface = .didone; p.fillsUp = true; p.pace = .fast; p.waves = 2
        p.diaryPattern = .dots; p.diaryHand = "Noteworthy"; p.diaryTextSize = 1.3; p.diaryCover = .royalBlue; p.diaryTurn = .slide; p.diaryTurnPace = .slow; p.diaryShowsEmptyDays = true
        p.diaryShowsTimes = false; p.diaryShowsSubjects = false; p.diaryShowsLengths = false; p.diaryShowsOutcomes = false; p.diaryShowsTimeline = false
        p.graphShowsGoal = false; p.graphUsesSubjectInks = false
        p.startSound = "Pop"; p.warningSound = ""; p.focusEndSound = ""; p.breakEndSound = ""; p.pageSound = "Pop"; p.volume = 0.1; p.repeatsEndSound = true
        p.shortcuts = [:]; p.menuBar = .nothing
        return p
    }()
}

@Suite struct InkThemeTests {
    private static let papers = Paper.shelf.map(\.paper) + ["#FF0000", "#00FF00", "#808080", "#FFFFFF", "#FFFF00"].map(Paper.init(rawValue:))
    private static let inks = Ink.bottles + ["#FFFF00", "#FFFFFF", "#00FF66", "#FF00FF"].map(Ink.init(rawValue:))

    @Test(arguments: inks, papers) func everyInkIsReadableOnEveryPaper(ink: Ink, paper: Paper) {
        for isDark in [false, true] {
            for breakInk in [nil, Ink(rawValue: "rust"), Ink(rawValue: "#FFFF00")] {
                let theme = InkTheme(ink: ink, breakInk: breakInk, paper: paper, systemIsDark: isDark)
                #expect(theme.onPaper.contrast(with: theme.paper) >= 4.5)
                #expect(theme.onInk.contrast(with: theme.ink) >= 4.5)
                #expect(theme.onWash.contrast(with: theme.wash) >= 4.5)
                #expect(theme.onPlate.contrast(with: theme.plate) >= 4.5)
                #expect(theme.quiet.contrast(with: theme.paper) >= 4)
            }
        }
    }

    /// Subjects lie on top of one another in a bar, so any two inks have to look different there.
    @Test(arguments: [false, true]) func inksAreEasyToTellApartOnTheGraph(isDark: Bool) {
        func distance(_ a: RGB, _ b: RGB) -> Double {
            let (a, b) = (OKLCH(a), OKLCH(b))
            func turn(_ color: OKLCH) -> (Double, Double) { (color.chroma * cos(color.hue * .pi / 180), color.chroma * sin(color.hue * .pi / 180)) }
            return hypot(a.lightness - b.lightness, hypot(turn(a).0 - turn(b).0, turn(a).1 - turn(b).1))
        }
        for main in Ink.bottles {
            let theme = InkTheme(ink: main, paper: isDark ? .dark : .light)
            let parts = Ink.bottles.map { ($0.name, theme.part(in: $0)) }
            for (index, (name, color)) in parts.enumerated() {
                #expect(color.contrast(with: theme.paper) >= 3, "\(name)")
                for (other, another) in parts[..<index] { #expect(distance(color, another) > 0.1, "\(name) and \(other)") }
            }
        }
    }
}
