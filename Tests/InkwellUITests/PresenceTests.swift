import Foundation
import InkwellCore
import Testing
@testable import InkwellUI

/// The app without its windows, on a clock the tests move by hand.
@MainActor
final class Desk {
    let model: AppModel
    private let scratch = ScratchFolder()
    var folder: URL { scratch.url }
    private let clock = Clock()
    var news = 0

    final class Clock: @unchecked Sendable {
        var date = Date(timeIntervalSince1970: 1_790_000_000)
        var uptime: TimeInterval = 5_000
    }

    var engine: TimerEngine { model.engine }
    var choices: Preferences { model.settings.values }

    init(_ change: (inout Preferences) -> Void = { _ in }) {
        let folder = scratch.url
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var preferences = Preferences()
        preferences.shortcuts = [:] // Leave the real ones alone.
        preferences.volume = 0
        preferences.asksForAim = .never
        change(&preferences)
        try! JSONEncoder().encode(preferences).write(to: folder.appendingPathComponent("settings.json"))
        let clock = clock
        model = AppModel(directory: folder, time: TimeSource(date: { clock.date }, uptime: { clock.uptime }))
        model.hasNews = { [unowned self] in news += 1 }
        model.showOverlay()
    }

    /// Lets the app catch up, as it does after every event.
    func settle() async { try? await Task.sleep(for: .milliseconds(15)) }

    func pass(_ seconds: TimeInterval) async {
        clock.date += seconds
        clock.uptime += seconds
        engine.tick()
        await settle()
    }

    func start() async {
        model.toggleTimer()
        await settle()
    }

    /// Runs the current phase to its end.
    func finish() async { await pass((engine.remaining ?? 0) + 0.1) }
}

@MainActor
@Suite struct PresenceTests {
    @Test func staysSmallThroughout() async {
        let desk = Desk()
        #expect(desk.model.presence == .mini)
        await desk.start()
        #expect(desk.engine.status == .running && desk.model.presence == .mini)
        await desk.finish()
        #expect(desk.engine.phase == .shortBreak && desk.model.presence == .mini && !desk.model.isWaitingForYou)
        await desk.finish()
        #expect(desk.engine.status == .ready && desk.model.presence == .mini && desk.model.isWaitingForYou)
        #expect(desk.model.faceState.note == "Your break is over")
        await desk.start()
        #expect(desk.model.presence == .mini && !desk.model.isWaitingForYou)
    }

    @Test func goingFullScreenLastsForThatBlock() async {
        let desk = Desk()
        await desk.start()
        desk.model.toggleMini()
        #expect(desk.model.presence == .cover)
        #expect(desk.choices.focusPresence == .mini, "only for now, so the setting stays")
        await desk.finish()
        #expect(desk.model.presence == .mini)
        await desk.finish()
        await desk.start()
        #expect(desk.model.presence == .mini)
    }

    @Test func goingFullScreenBeforeStartingStaysForTheBlock() async {
        let desk = Desk()
        desk.model.show(as: .cover)
        await desk.start()
        #expect(desk.model.presence == .cover)
        desk.model.toggleMini()
        #expect(desk.model.presence == .mini)
    }

    @Test func everyPartOfTheDayCanHaveItsOwnForm() async {
        let desk = Desk { $0.waitingPresence = .cover; $0.focusPresence = .seeThrough; $0.breakPresence = .cover }
        #expect(desk.model.presence == .cover)
        await desk.start()
        #expect(desk.model.presence == .seeThrough)
        await desk.finish()
        #expect(desk.model.presence == .cover)
    }

    @Test func aSeeThroughTimerGetsSmallWhenItNeedsYou() async {
        let desk = Desk { $0.focusPresence = .seeThrough; $0.breakPresence = .seeThrough }
        await desk.start()
        #expect(desk.model.presence == .seeThrough)
        desk.engine.pause(.asleep)
        #expect(desk.model.presence == .mini && desk.model.isWaitingForYou, "there is nothing to press on a see-through timer")
        desk.engine.resume()
        #expect(desk.model.presence == .seeThrough)
        desk.model.ask()
        #expect(desk.model.presence == .mini)
        desk.model.answer("Read chapter 5")
        #expect(desk.model.presence == .seeThrough)
        await desk.finish()
        await desk.finish()
        #expect(desk.engine.status == .ready && desk.model.presence == .mini)
    }

    @Test func pausingItYourselfIsNothingToTellYouAbout() async {
        let desk = Desk()
        await desk.start()
        desk.engine.pause()
        #expect(!desk.model.isWaitingForYou)
        desk.engine.resume()
        desk.engine.pause(.asleep)
        #expect(desk.model.isWaitingForYou)
    }

    @Test func clickingStartsAndPausesUnlessYouChooseOtherwise() async {
        let desk = Desk()
        desk.model.perform(desk.choices.miniClick)
        #expect(desk.engine.status == .running)
        desk.model.perform(desk.choices.miniClick)
        #expect(desk.engine.status == .paused(.user))
        desk.model.perform(desk.choices.miniOptionClick)
        #expect(desk.model.presence == .cover)
        desk.model.perform(.hide)
        #expect(!desk.model.overlayIsVisible)
    }

    @Test func aHiddenTimerComesBackWhenABlockEndsUnlessYouSayNot() async {
        let desk = Desk()
        await desk.start()
        desk.model.hideOverlay()
        await desk.finish()
        #expect(desk.model.overlayIsVisible && desk.news == 1)

        let hidden = Desk { $0.comesBackAtEnd = false; $0.opensControlsAtEnd = false }
        await hidden.start()
        hidden.model.hideOverlay()
        await hidden.finish()
        #expect(!hidden.model.overlayIsVisible && hidden.news == 0)
    }

    @Test func canKeepOutOfSightUntilSomethingIsTimed() async {
        let desk = Desk { $0.miniHidesWhenIdle = true }
        #expect(!desk.model.isShowing)
        await desk.start()
        #expect(desk.model.isShowing)
        await desk.finish()
        #expect(desk.model.isShowing)
        desk.model.endSession()
        await desk.settle()
        #expect(!desk.model.isShowing)
    }

    @Test func openingTheAppAgainBringsTheTimerThenTheWindow() async {
        let desk = Desk()
        var windows = 0
        desk.model.openWindow = { _ in windows += 1 }
        desk.model.hideOverlay()
        desk.model.reopen()
        #expect(desk.model.overlayIsVisible && desk.model.presence == .mini && windows == 0)
        desk.model.reopen()
        #expect(windows == 1)
    }

    @Test func saysTheRightThingAfterALongBreakAndWithoutBreaks() async {
        let long = Desk { $0.plan.blocksBeforeLongBreak = 1 }
        await long.start()
        await long.finish()
        #expect(long.engine.phase == .longBreak)
        await long.finish()
        #expect(long.model.isWaitingForYou && long.model.faceState.note == "Your break is over")

        let none = Desk { $0.plan.takesBreaks = false }
        await none.start()
        await none.finish()
        #expect(none.model.isWaitingForYou && none.model.faceState.note == "Block finished")
    }

    @Test func theInkCanFillUpInsteadOfRunningOut() async {
        for fillsUp in [false, true] {
            let desk = Desk { $0.fillsUp = fillsUp }
            await desk.start()
            await desk.pass(300)
            #expect(abs(desk.model.faceState.inkLevel - (fillsUp ? 0.2 : 0.8)) < 0.001)
            #expect(desk.model.faceState.percent == 20)
            #expect(desk.model.faceState.clockInWords == "20:00 left")
        }
    }

    @Test func canCountTheTimeSpentInstead() async {
        let desk = Desk { $0.showsTimeSoFar = true }
        #expect(desk.model.faceState.clock == "25:00", "how long the block will be")
        await desk.start()
        await desk.pass(300)
        #expect(desk.model.faceState.clockInWords == "5:00 so far")
        await desk.finish()
        #expect(desk.model.faceState.clockInWords == "5:00 left", "a break always counts down")
    }

    @Test func goesOverUntilYouTakeYourBreak() async {
        let desk = Desk { $0.plan.goesIntoOvertime = true }
        await desk.start()
        await desk.finish()
        #expect(desk.engine.phase == .focus && desk.model.faceState.isOvertime && desk.news == 1)
        await desk.pass(130)
        #expect(desk.model.faceState.headline == "+2" && desk.model.faceState.clockInWords == "2:10 over")
        desk.model.takeOrSkipBreak()
        await desk.settle()
        #expect(desk.engine.phase == .shortBreak && desk.model.log.sessions.map(\.seconds) == [1630.1])
    }

    @Test func aDayOffHasNoGoal() {
        let desk = Desk { $0.daysOff = Set(1...7) }
        #expect(desk.model.goalToday == 0 && desk.model.todayText == "0m today")
        desk.model.settings.daysOff = []
        #expect(desk.model.goalToday == 7200 && desk.model.todayText == "0m of 2h today")
    }
}

@MainActor
@Suite struct AimTests {
    @Test func asksBeforeTheFirstBlockThenRemembers() async {
        let desk = Desk { $0.asksForAim = .whenEmpty }
        await desk.start()
        #expect(desk.model.question != nil && desk.engine.status == .ready)
        desk.model.answer("  Problem   set 7 ")
        #expect(desk.engine.status == .running && desk.choices.aim == "Problem set 7")
        await desk.finish()
        #expect(desk.model.log.sessions.map(\.aim) == ["Problem set 7"])
    }

    @Test func anEmptyAnswerStartsAnywayUnlessYouInsist() async {
        let easy = Desk { $0.asksForAim = .whenEmpty }
        await easy.start()
        easy.model.answer("")
        #expect(easy.engine.status == .running)

        let strict = Desk { $0.asksForAim = .whenEmpty; $0.needsAim = true }
        await strict.start()
        strict.model.answer("   ")
        #expect(strict.engine.status == .ready && strict.model.question != nil)
        strict.model.answer("Essay plan")
        #expect(strict.engine.status == .running)
    }

    @Test func whatIsTypedInTheFieldCountsWhenYouPressStart() async {
        let desk = Desk { $0.asksForAim = .whenEmpty }
        desk.model.draft.text = "Essay plan"
        await desk.start()
        #expect(desk.engine.status == .running && desk.model.question == nil && desk.engine.aim == "Essay plan")
    }

    @Test func changingItRelabelsTheBlock() async {
        let desk = Desk { $0.aim = "Essay plan" }
        await desk.start()
        await desk.pass(60)
        desk.model.setAim("Essay draft")
        desk.model.endSession()
        await desk.settle()
        #expect(desk.model.log.sessions.map(\.aim) == ["Essay draft"])
    }

    @Test func asksHowItWentAndClearsWhatIsDone() async {
        let desk = Desk { $0.aim = "Essay plan" }
        await desk.start()
        await desk.finish()
        #expect(desk.model.review?.aim == "Essay plan")
        desk.model.report(.done)
        #expect(desk.model.review == nil && desk.choices.aim.isEmpty)
        #expect(desk.model.log.sessions.last?.outcome == .done)
    }

    @Test func keepsWhatIsNotDoneUnlessYouPreferACleanSlate() async {
        for keeps in [true, false] {
            let desk = Desk { $0.aim = "Essay plan"; $0.keepsUnfinishedAim = keeps }
            await desk.start()
            await desk.finish()
            desk.model.report(.partly)
            #expect(desk.choices.aim == (keeps ? "Essay plan" : ""))
            #expect(desk.model.log.openAims(since: .distantPast, limit: 5).map(\.aim) == ["Essay plan"])
        }
    }

    @Test func remindsYouEverySoOften() async {
        let desk = Desk { $0.aim = "Essay plan"; $0.aimReminderMinutes = 5; $0.opensControlsAtEnd = false }
        await desk.start()
        // The reminder comes with the app's own once-a-second tick.
        await desk.pass(301)
        try? await Task.sleep(for: .milliseconds(1100))
        #expect(desk.news == 1)
        await desk.pass(120)
        try? await Task.sleep(for: .milliseconds(1100))
        #expect(desk.news == 1)
    }

    @Test func theBlockBeingTimedIsAlreadyInTheDiary() async {
        let desk = Desk { $0.aim = "Essay plan" }
        await desk.start()
        await desk.pass(605)
        await desk.start() // Pauses.
        #expect(desk.model.inProgress?.aim == "Essay plan" && desk.model.inProgress?.seconds == 600)
        #expect(desk.model.sessionsSoFar.count == 1 && desk.model.log.sessions.isEmpty)
        desk.model.endSession()
        await desk.settle()
        #expect(desk.model.inProgress == nil && desk.model.sessionsSoFar.count == 1)
    }

    @Test func pickingSomethingUpBringsItsSubject() async {
        let desk = Desk()
        let maths = desk.model.log.addSubject(named: "Maths")!
        desk.model.workAgain(on: "Problem set 7", subject: maths.id)
        #expect(desk.choices.aim == "Problem set 7" && desk.engine.subjectID == maths.id && desk.model.draft.text == "Problem set 7")
    }
}

/// A folder for one test, gone again afterwards.
final class ScratchFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("inkwell-tests-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: url) }
}
