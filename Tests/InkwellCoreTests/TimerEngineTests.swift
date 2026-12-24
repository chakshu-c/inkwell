import Foundation
import Testing
@testable import InkwellCore

/// A clock the tests move by hand.
@MainActor
final class FakeTime {
    var date = Date(timeIntervalSince1970: 1_790_000_000)
    var uptime: TimeInterval = 5_000

    var source: TimeSource { TimeSource(date: { self.date }, uptime: { self.uptime }) }

    /// Awake time: both clocks move.
    func pass(_ seconds: TimeInterval) {
        date += seconds
        uptime += seconds
    }

    /// Asleep: only the time of day moves.
    func sleep(_ seconds: TimeInterval) { date += seconds }
}

@MainActor
final class Rig {
    let time = FakeTime()
    let engine: TimerEngine
    let subject = UUID()
    var logged: [StudySession] = []
    var events: [TimerEngine.Event] = []

    init(_ change: (inout TimerPlan) -> Void = { _ in }) {
        var plan = TimerPlan()
        change(&plan)
        engine = TimerEngine(plan: plan, subjectID: subject, time: time.source)
        engine.onSessionLogged = { [unowned self] in logged.append($0) }
        engine.onEvent = { [unowned self] in events.append($0) }
    }

    /// Runs the clock the way the app does, ticking four times a second.
    func run(_ seconds: TimeInterval, step: TimeInterval = 0.25) {
        var left = seconds
        while left > 0.0001 {
            let slice = min(step, left)
            time.pass(slice)
            engine.tick()
            left -= slice
        }
    }
}

@MainActor
@Suite struct TimerEngineTests {
    @Test func fullBlockLogsExactlyWhatWasPlannedThenStartsTheBreak() {
        let rig = Rig()
        rig.engine.start()
        rig.run(25 * 60)
        #expect(rig.logged.count == 1)
        #expect(rig.logged[0].seconds == 1500)
        #expect(rig.logged[0].reachedPlan)
        #expect(rig.logged[0].subjectID == rig.subject)
        #expect(rig.engine.phase == .shortBreak)
        #expect(rig.engine.status == .running)
        #expect(rig.events == [.started(.focus), .finished(.focus), .started(.shortBreak)])
    }

    @Test func aLateTickNeverLogsMoreThanThePlan() {
        let rig = Rig()
        rig.engine.start()
        rig.time.pass(25 * 60 + 90)
        rig.engine.tick()
        #expect(rig.logged.map(\.seconds) == [1500])
        #expect(rig.engine.elapsed == 0)
    }

    @Test func pausedTimeIsNotCounted() {
        let rig = Rig()
        rig.engine.start()
        rig.run(600)
        rig.engine.pause()
        #expect(rig.engine.status == .paused(.user))
        rig.run(3600)
        #expect(rig.engine.elapsed == 600)
        rig.engine.resume()
        rig.run(900)
        #expect(rig.logged.count == 1)
        #expect(rig.logged[0].segments.map(\.seconds) == [600, 900])
        let gap = rig.logged[0].segments[1].start.timeIntervalSince(rig.logged[0].segments[0].end)
        #expect(abs(gap - 3600) < 0.01)
    }

    @Test func sleepIsNotCountedEvenWithoutAWarning() {
        let rig = Rig()
        rig.engine.start()
        rig.run(300)
        rig.time.sleep(8 * 3600)
        rig.engine.tick()
        #expect(rig.engine.elapsed == 300)
        #expect(rig.engine.phase == .focus)
        rig.engine.end()
        #expect(rig.logged.map(\.seconds) == [300])
    }

    @Test func breaksKeepGoingWhileTheLidIsShut() {
        let rig = Rig()
        rig.engine.start()
        rig.run(1500)
        #expect(rig.engine.phase == .shortBreak)
        rig.time.sleep(301)
        rig.engine.tick()
        #expect(rig.engine.phase == .focus)
        #expect(rig.engine.status == .ready)
    }

    @Test func lockingPausesFocusButNotABreak() {
        let rig = Rig()
        rig.engine.start()
        rig.run(60)
        rig.engine.pause(.locked)
        #expect(rig.engine.status == .paused(.locked))
        rig.engine.resume()
        rig.engine.takeBreak()
        rig.engine.pause(.locked)
        #expect(rig.engine.phase == .shortBreak)
        #expect(rig.engine.status == .running)
        rig.engine.pause()
        #expect(rig.engine.status == .paused(.user))
    }

    @Test func longBreakComesAfterTheFourthBlockAndTheCountStartsOver() {
        let rig = Rig { $0.startsFocusAutomatically = true }
        rig.engine.start()
        var breaks: [Phase] = []
        rig.engine.onEvent = { if case .started(let phase) = $0, phase.isBreak { breaks.append(phase) } }
        for _ in 0..<5 {
            rig.run(1500)
            rig.run(rig.engine.phase == .longBreak ? 900 : 300)
        }
        #expect(breaks == [.shortBreak, .shortBreak, .shortBreak, .longBreak, .shortBreak])
        #expect(rig.logged.count == 5)
        #expect(rig.engine.blocksDone == 1)
    }

    @Test func takingABreakEarlyLogsTheTimeSoFar() {
        let rig = Rig()
        rig.engine.start()
        rig.run(700)
        rig.engine.takeBreak()
        #expect(rig.logged.map(\.seconds) == [700])
        #expect(rig.logged[0].reachedPlan == false)
        #expect(rig.engine.phase == .shortBreak)
        #expect(rig.engine.status == .running)
    }

    @Test func takingABreakWhilePausedWorksToo() {
        let rig = Rig()
        rig.engine.start()
        rig.run(120)
        rig.engine.pause()
        rig.run(600)
        rig.engine.takeBreak()
        #expect(rig.logged.map(\.seconds) == [120])
        #expect(rig.engine.phase == .shortBreak)
    }

    @Test func skippingABreakStartsFocusRightAway() {
        let rig = Rig()
        rig.engine.start()
        rig.run(1500)
        rig.run(10)
        rig.engine.skipBreak()
        #expect(rig.engine.phase == .focus)
        #expect(rig.engine.status == .running)
        #expect(rig.logged.count == 1)
    }

    @Test func focusWaitsForYouUnlessToldToStartByItself() {
        let waits = Rig()
        waits.engine.start()
        waits.run(1500 + 300)
        #expect(waits.engine.phase == .focus)
        #expect(waits.engine.status == .ready)

        let goes = Rig { $0.startsFocusAutomatically = true }
        goes.engine.start()
        goes.run(1500 + 300)
        #expect(goes.engine.status == .running)
    }

    @Test func focusNeverStartsByItselfWhenNobodyIsThere() {
        let rig = Rig { $0.startsFocusAutomatically = true }
        rig.engine.mayStartUnattended = { false }
        rig.engine.start()
        rig.run(1500 + 300 + 600)
        #expect(rig.engine.phase == .focus)
        #expect(rig.engine.status == .ready)
        #expect(rig.logged.count == 1)
    }

    @Test func breaksCanWaitToBeStarted() {
        let rig = Rig { $0.startsBreaksAutomatically = false }
        rig.engine.start()
        rig.run(1500)
        #expect(rig.engine.phase == .shortBreak)
        #expect(rig.engine.status == .ready)
        #expect(rig.engine.inkLevel == 0)
        rig.engine.start()
        #expect(rig.engine.status == .running)
    }

    @Test func withoutBreaksOneBlockLeadsToTheNext() {
        let rig = Rig { $0.takesBreaks = false }
        rig.engine.start()
        rig.run(1500)
        #expect(rig.engine.phase == .focus)
        #expect(rig.engine.status == .ready)
        rig.engine.start()
        rig.engine.takeBreak()
        #expect(rig.engine.phase == .focus)
        #expect(rig.engine.status == .running)
    }

    @Test func endingLogsAndResets() {
        let rig = Rig()
        rig.engine.start()
        rig.run(1500 + 300)
        rig.engine.start()
        rig.run(42)
        rig.engine.end()
        #expect(rig.logged.map(\.seconds) == [1500, 42])
        #expect(rig.engine.isIdle)
        #expect(rig.engine.inkLevel == 1)
        #expect(rig.events.last == .ended)
    }

    @Test func endingWhilePausedLogsOnce() {
        let rig = Rig()
        rig.engine.start()
        rig.run(200)
        rig.engine.pause()
        rig.engine.end()
        #expect(rig.logged.map(\.seconds) == [200])
        rig.engine.end()
        #expect(rig.logged.count == 1)
    }

    @Test func aFewAccidentalSecondsAreNotLogged() {
        let rig = Rig()
        rig.engine.start()
        rig.run(4)
        #expect(rig.engine.unfinishedSession == nil)
        rig.engine.end()
        #expect(rig.logged.isEmpty)
    }

    @Test func countingUpGoesOnUntilYouStop() {
        let rig = Rig { $0.style = .openEnded }
        rig.engine.start()
        #expect(rig.engine.remaining == nil)
        rig.run(1800, step: 1)
        #expect(abs(rig.engine.inkLevel - 0.5) < 0.001)
        #expect(rig.engine.displaySeconds == 1800)
        rig.run(3 * 3600, step: 1)
        #expect(rig.engine.phase == .focus)
        #expect(abs(rig.engine.inkLevel - 0.5) < 0.001)
        rig.engine.end()
        #expect(rig.logged.map(\.seconds) == [3.5 * 3600])
        #expect(rig.logged[0].plannedSeconds == nil)
    }

    @Test func addingTimeMakesTheBlockLonger() {
        let rig = Rig()
        rig.engine.start()
        rig.run(1200)
        rig.engine.extend(by: 300)
        #expect(rig.engine.remaining == 600)
        rig.run(600)
        #expect(rig.logged.map(\.seconds) == [1800])
        #expect(rig.logged[0].plannedSeconds == 1800)
        #expect(rig.engine.phase == .shortBreak)
    }

    @Test func changingLengthsLeavesTheRunningBlockAlone() {
        let rig = Rig()
        rig.engine.start()
        rig.run(60)
        rig.engine.plan.focus = 50 * 60
        #expect(rig.engine.duration == 1500)
        rig.engine.end()
        #expect(rig.engine.duration == 3000)
        rig.engine.plan.focus = 10 * 60
        #expect(rig.engine.duration == 600)
    }

    @Test func changingSubjectRelabelsTheBlock() {
        let rig = Rig()
        let other = UUID()
        rig.engine.start()
        rig.run(60)
        rig.engine.subjectID = other
        rig.engine.end()
        #expect(rig.logged.map(\.subjectID) == [other])
    }

    @Test func whatYouAreWorkingOnGoesWithTheBlock() {
        let rig = Rig()
        rig.engine.aim = "Problem set 7"
        rig.engine.start()
        rig.run(60)
        rig.engine.aim = "Problem set 8"
        rig.run(60)
        #expect(rig.engine.unfinishedSession?.aim == "Problem set 8")
        rig.engine.end()
        #expect(rig.logged.map(\.aim) == ["Problem set 8"])
    }

    @Test func warnsOnceBeforeTheEnd() {
        let rig = Rig { $0.warning = 120 }
        rig.engine.start()
        rig.run(23 * 60 - 1)
        #expect(!rig.events.contains(.nearlyDone(.focus)))
        rig.run(30)
        #expect(rig.events.filter { $0 == .nearlyDone(.focus) }.count == 1)
        // With more time added, it's worth saying again.
        rig.engine.extend(by: 600)
        rig.run(601)
        #expect(rig.events.filter { $0 == .nearlyDone(.focus) }.count == 2)
    }

    @Test func aWarningLongerThanTheBlockIsLeftOut() {
        let rig = Rig { $0.focus = 60; $0.warning = 300 }
        rig.engine.start()
        rig.run(59)
        #expect(!rig.events.contains(.nearlyDone(.focus)))
    }

    @Test func overtimeCountsUntilYouTakeYourBreak() {
        let rig = Rig { $0.goesIntoOvertime = true }
        rig.engine.start()
        rig.run(25 * 60)
        #expect(rig.engine.phase == .focus && rig.engine.status == .running && rig.logged.isEmpty)
        #expect(rig.events == [.started(.focus), .timeIsUp])
        rig.run(200)
        #expect(rig.engine.overtime == 200 && rig.engine.displaySeconds == 200 && rig.engine.inkLevel == 0)
        rig.engine.takeBreak()
        #expect(rig.logged.map(\.seconds) == [1700] && rig.logged[0].reachedPlan && rig.engine.phase == .shortBreak)
        #expect(rig.engine.overtime == nil)
        // Breaks still end by themselves.
        rig.run(300)
        #expect(rig.engine.phase == .focus && rig.engine.status == .ready)
    }

    @Test func addingTimeInOvertimeCountsFromNow() {
        let rig = Rig { $0.goesIntoOvertime = true }
        rig.engine.start()
        rig.run(1600)
        rig.engine.extend(by: 300)
        #expect(rig.engine.overtime == nil && rig.engine.remaining == 300)
        rig.run(300)
        #expect(rig.events.filter { $0 == .timeIsUp }.count == 2)
    }

    @Test func timeAwayIsHandedBack() {
        let rig = Rig()
        rig.engine.start()
        rig.run(1000)
        rig.engine.pauseForAbsence(lasting: 300)
        #expect(rig.engine.status == .paused(.away))
        #expect(rig.engine.elapsed == 700)
        rig.engine.resume()
        rig.run(10)
        rig.engine.end()
        #expect(rig.logged[0].segments.map(\.seconds) == [700, 10])
    }

    @Test func timeAwayNeverEatsIntoWhatCameBeforeAPause() {
        let rig = Rig()
        rig.engine.start()
        rig.run(400)
        rig.engine.pause()
        rig.engine.resume()
        rig.run(100)
        rig.engine.pauseForAbsence(lasting: 300)
        #expect(rig.engine.elapsed == 400)
        rig.engine.end()
        #expect(rig.logged.map(\.seconds) == [400])
    }

    @Test func theUnfinishedCopyIncludesTheCurrentStretch() {
        let rig = Rig()
        rig.engine.start()
        rig.run(100)
        rig.engine.pause()
        rig.engine.resume()
        rig.run(50)
        #expect(rig.engine.unfinishedSession?.segments.map(\.seconds) == [100, 50])
        rig.engine.end()
        #expect(rig.engine.unfinishedSession == nil)
    }

    @Test func everySecondIsShownOnceInOrder() {
        let rig = Rig()
        rig.engine.start()
        var shown = [rig.engine.displaySeconds]
        for _ in 0..<(1499 * 4) {
            rig.time.pass(0.25)
            rig.engine.tick()
            if rig.engine.displaySeconds != shown.last { shown.append(rig.engine.displaySeconds) }
        }
        #expect(shown == Array((1...1500).reversed()))
    }

    @Test func inkDrainsInFocusAndRefillsInTheBreak() {
        let rig = Rig()
        #expect(rig.engine.inkLevel == 1)
        rig.engine.start()
        rig.run(750)
        #expect(abs(rig.engine.inkLevel - 0.5) < 0.001)
        rig.run(750)
        #expect(rig.engine.inkLevel == 0)
        rig.run(150)
        #expect(abs(rig.engine.inkLevel - 0.5) < 0.001)
    }
}
