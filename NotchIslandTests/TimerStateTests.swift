import Foundation
import Testing
@testable import NotchIsland

struct TimerStateTests {
    private let start = Date(timeIntervalSinceReferenceDate: 100_000)

    @Test func schedulesLongBreakAfterEveryFourthFocusSession() {
        var timer = TimerState(mode: .pomodoro)
        var now = start
        for session in 1...4 {
            #expect(timer.cycle == session)
            timer.start(at: now)
            now += 25 * 60
            #expect(timer.finishIfDue(at: now) == .focus)
            let expected: TimerState.Phase = session == 4 ? .longBreak : .shortBreak
            #expect(timer.phase == expected)
            #expect(timer.status == .ready)

            timer.start(at: now)
            now += session == 4 ? 15 * 60 : 5 * 60
            #expect(timer.finishIfDue(at: now) == expected)
            #expect(timer.phase == .focus)
        }
        #expect(timer.cycle == 1)
    }

    @Test func resumingUsesOnlyUnspentTime() {
        var timer = TimerState(mode: .pomodoro)
        timer.focusMinutes = 2
        timer.start(at: start)
        timer.pause(at: start + 35)
        #expect(timer.remaining(at: start + 90) == 85)

        timer.start(at: start + 200)
        #expect(timer.finishIfDue(at: start + 284) == nil)
        #expect(timer.finishIfDue(at: start + 285) == .focus)
        #expect(timer.finishIfDue(at: start + 285) == nil)
    }

    @Test func resetClearsCycleAndCustomTimerUsesSelectedDuration() {
        var timer = TimerState(mode: .pomodoro)
        timer.start(at: start)
        _ = timer.finishIfDue(at: start + 1500)
        timer.reset()
        #expect(timer.phase == .focus)
        #expect(timer.cycle == 1)
        #expect(timer.remaining(at: start) == 1500)

        timer.select(.custom)
        timer.customMinutes = 7
        timer.start(at: start)
        #expect(timer.finishIfDue(at: start + 419) == nil)
        #expect(timer.finishIfDue(at: start + 420) == .custom)
        #expect(timer.status == .ready)
    }
}
