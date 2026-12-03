import Foundation
import Testing
@testable import NotchIsland

@MainActor
@Suite("Moduł Minutnik")
struct TimerModuleTests {
    @Test(.timeLimit(.minutes(1)))
    func runningTimerShowsActivityAndPauseOrResetEndsIt() async {
        let notifier = MockTimerNotifier()
        let module = TimerModule(notifier: notifier)
        var updates = module.activityUpdates.makeAsyncIterator()

        module.toggle()   // przed start() moduł nic nie robi
        #expect(module.state.status == .ready)

        module.start()
        module.toggle()
        #expect(notifier.prepared)
        #expect(module.state.status.deadline != nil)
        #expect(await updates.next() == .end(key: "finished"))
        guard case .show(let running)? = await updates.next() else {
            Issue.record("brak aktywności")
            return
        }
        #expect(running.key == "running")
        #expect(running.priority == .low)

        module.toggle()   // pauza
        guard case .paused = module.state.status else {
            Issue.record("timer nie jest zatrzymany")
            return
        }
        #expect(await updates.next() == .end(key: "running"))

        module.reset()
        #expect(module.state.status == .ready)
        #expect(await updates.next() == .endAll)
        #expect(notifier.finishedPhases.isEmpty)
    }

    @Test func minutesAreClampedAndLockedWhileRunning() {
        let module = TimerModule(notifier: MockTimerNotifier())
        module.start()
        module.setMinutes(999, for: \.customMinutes)
        #expect(module.state.customMinutes == 180)
        module.toggle()
        module.setMinutes(5, for: \.customMinutes)
        #expect(module.state.customMinutes == 180)
        module.stop()
        guard case .paused = module.state.status else {
            Issue.record("wyłączenie modułu powinno zatrzymać odliczanie")
            return
        }
    }
}
