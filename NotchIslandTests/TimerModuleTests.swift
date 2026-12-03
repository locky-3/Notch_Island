import Foundation
import Testing
@testable import NotchIsland

@MainActor
@Suite("Moduł Minutnik")
struct TimerModuleTests {
    @Test(.timeLimit(.minutes(1)))
    func timerStaysOnIslandWhilePausedAndLeavesOnStop() async {
        let notifier = MockTimerNotifier()
        let module = TimerModule(notifier: notifier, settings: .ephemeral())
        var updates = module.activityUpdates.makeAsyncIterator()

        module.startTimer(minutes: 5)   // przed start() moduł nic nie robi
        #expect(!module.isActive)

        module.start()
        module.startTimer(minutes: 5)
        #expect(notifier.prepared)
        #expect(module.state.remaining(at: .now) > 290)
        #expect(await updates.next() == .end(key: TimerModule.finishedKey))
        guard case .show(let running)? = await updates.next() else {
            Issue.record("brak aktywności")
            return
        }
        #expect(running.key == TimerModule.runningKey)
        #expect(running.priority == .medium)

        module.togglePause()
        #expect(module.isPaused)   // aktywność zostaje: wstrzymany minutnik nadal widać
        module.togglePause()
        #expect(!module.isPaused && module.isActive)

        module.cancel()
        #expect(!module.isActive)
        #expect(await updates.next() == .endAll)
        #expect(notifier.finishedPhases.isEmpty)
    }

    @Test func pomodoroUsesDurationsFromSettings() {
        let settings = SettingsStore.ephemeral()
        settings.timerFocusMinutes = 50
        let module = TimerModule(notifier: MockTimerNotifier(), settings: settings)
        module.start()
        module.startPomodoro()
        #expect(module.state.mode == .pomodoro)
        #expect(module.state.phase == .focus)
        #expect(module.state.remaining(at: .now) > 49 * 60)
        module.stop()
        #expect(!module.isActive)
        #expect(!module.isEnabled)
    }

    @Test func minutesAreClamped() {
        let module = TimerModule(notifier: MockTimerNotifier(), settings: .ephemeral())
        module.start()
        module.startTimer(minutes: 999)
        #expect(module.state.customMinutes == TimerState.minuteRange.upperBound)
        module.cancel()
    }
}
