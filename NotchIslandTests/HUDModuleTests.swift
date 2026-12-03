import Foundation
import Testing
@testable import NotchIsland

@MainActor
struct HUDModuleTests {
    @Test(.timeLimit(.minutes(1)))
    func repeatedChangesRefreshTheSameHighestPriorityActivity() async {
        let mediaKeys = MockMediaKeyService()
        let module = HUDModule(service: mediaKeys)
        var updates = module.activityUpdates.makeAsyncIterator()

        module.start()
        #expect(mediaKeys.isIntercepting)

        mediaKeys.send(.volume(level: 0.5, isMuted: false))
        let first = await updates.next()
        #expect(first == .show(Activity(
            moduleID: "hud", key: "level", priority: .highest, lifetime: .timed(.milliseconds(1500))
        )))
        #expect(module.event == .volume(level: 0.5, isMuted: false))

        mediaKeys.send(.brightness(level: 0.75))
        let second = await updates.next()
        #expect(second == first)
        #expect(module.event == .brightness(level: 0.75))

        var queue = ActivityQueue()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let refresh = start.addingTimeInterval(1)
        if let first, let second {
            queue.apply(first, moduleID: module.id, now: start)
            queue.apply(second, moduleID: module.id, now: refresh)
            #expect(queue.count == 1)
            #expect(queue.nextExpiry == refresh.addingTimeInterval(1.5))
        }

        module.stop()
        #expect(!mediaKeys.isIntercepting)
        #expect(module.event == nil)
        let stopped = await updates.next()
        #expect(stopped == .endAll)
    }
}
