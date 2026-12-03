import Foundation
import Testing
@testable import NotchIsland

@Suite("ActivityQueue")
struct ActivityQueueTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1_000)
    private let noModulePriority: (String) -> Int = { _ in 0 }

    private func activity(
        _ moduleID: String,
        _ key: String,
        _ priority: ActivityPriority,
        _ lifetime: ActivityLifetime = .continuous
    ) -> Activity {
        Activity(moduleID: moduleID, key: key, priority: priority, lifetime: lifetime)
    }

    @Test func emptyQueueHasNoCurrentActivity() {
        let queue = ActivityQueue()
        #expect(queue.current(now: t0, modulePriority: noModulePriority) == nil)
        #expect(queue.nextExpiry == nil)
    }

    @Test func higherPriorityWins() {
        var queue = ActivityQueue()
        queue.show(activity("music", "playing", .medium), now: t0)
        queue.show(activity("battery", "charging", .high, .timed(.seconds(3))), now: t0)
        queue.show(activity("timer", "running", .low), now: t0)
        #expect(queue.current(now: t0, modulePriority: noModulePriority)?.moduleID == "battery")
    }

    @Test func timedActivityInterruptsContinuousOfSamePriority() {
        var queue = ActivityQueue()
        queue.show(activity("music", "trackChanged", .medium, .timed(.seconds(2))), now: t0)
        queue.show(activity("calendar", "upcoming", .medium), now: t0.addingTimeInterval(0.5))
        #expect(queue.current(now: t0.addingTimeInterval(1), modulePriority: noModulePriority)?.key == "trackChanged")
    }

    @Test func modulePriorityBreaksTies() {
        var queue = ActivityQueue()
        queue.show(activity("music", "playing", .medium), now: t0)
        queue.show(activity("calendar", "upcoming", .medium), now: t0)
        let priorities = ["calendar": 10, "music": 5]
        #expect(queue.current(now: t0) { priorities[$0] ?? 0 }?.moduleID == "calendar")
    }

    @Test func newerActivityWinsFullTie() {
        var queue = ActivityQueue()
        queue.show(activity("a", "x", .low), now: t0)
        queue.show(activity("b", "x", .low), now: t0)
        #expect(queue.current(now: t0, modulePriority: noModulePriority)?.moduleID == "b")
    }

    @Test func continuousActivityReturnsAfterTimedOneExpires() {
        var queue = ActivityQueue()
        queue.show(activity("music", "playing", .medium), now: t0)
        queue.show(activity("battery", "charging", .high, .timed(.seconds(3))), now: t0)

        #expect(queue.nextExpiry == t0.addingTimeInterval(3))
        #expect(queue.current(now: t0.addingTimeInterval(2.9), modulePriority: noModulePriority)?.moduleID == "battery")
        // Wygasła aktywność jest pomijana jeszcze przed sprzątaniem.
        #expect(queue.current(now: t0.addingTimeInterval(3), modulePriority: noModulePriority)?.moduleID == "music")

        let removed = queue.removeExpired(now: t0.addingTimeInterval(3))
        #expect(removed)
        #expect(queue.count == 1)
        #expect(queue.nextExpiry == nil)
    }

    @Test func reshowingTimedActivityExtendsIt() {
        var queue = ActivityQueue()
        queue.show(activity("hud", "volume", .highest, .timed(.milliseconds(1500))), now: t0)
        queue.show(activity("hud", "volume", .highest, .timed(.milliseconds(1500))), now: t0.addingTimeInterval(1))
        #expect(queue.count == 1)
        #expect(queue.nextExpiry == t0.addingTimeInterval(2.5))
        #expect(queue.current(now: t0.addingTimeInterval(2), modulePriority: noModulePriority)?.key == "volume")
    }

    @Test func endRemovesOnlyThatActivity() {
        var queue = ActivityQueue()
        queue.apply(.show(activity("music", "playing", .medium)), moduleID: "music", now: t0)
        queue.apply(.show(activity("music", "trackChanged", .medium, .timed(.seconds(2)))), moduleID: "music", now: t0)
        queue.apply(.end(key: "trackChanged"), moduleID: "music", now: t0)
        #expect(queue.current(now: t0, modulePriority: noModulePriority)?.key == "playing")
    }

    @Test func endAllRemovesModuleActivities() {
        var queue = ActivityQueue()
        queue.apply(.show(activity("music", "playing", .medium)), moduleID: "music", now: t0)
        queue.apply(.show(activity("timer", "running", .low)), moduleID: "timer", now: t0)
        queue.apply(.endAll, moduleID: "music", now: t0)
        #expect(queue.count == 1)
        #expect(queue.current(now: t0, modulePriority: noModulePriority)?.moduleID == "timer")
    }

    @Test func moduleCannotPostActivityForAnotherModule() {
        var queue = ActivityQueue()
        queue.apply(.show(activity("battery", "charging", .high)), moduleID: "demo", now: t0)
        let current = queue.current(now: t0, modulePriority: noModulePriority)
        #expect(current?.moduleID == "demo")
        #expect(current?.key == "charging")
    }
}
