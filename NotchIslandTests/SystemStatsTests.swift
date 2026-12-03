import Foundation
import Testing
@testable import NotchIsland

struct SystemStatsTests {
    @Test func computesCPUFromPerCoreDeltasIncludingWraparound() {
        let before = [
            CPUTicks(user: .max - 9, system: 40, nice: 0, idle: 20),
            CPUTicks(user: 100, system: 40, nice: 0, idle: 30)
        ]
        let after = [
            CPUTicks(user: 10, system: 48, nice: 2, idle: 40),
            CPUTicks(user: 120, system: 45, nice: 5, idle: 50)
        ]
        #expect(CPUTicks.usage(previous: before, current: after) == 0.6)
        #expect(CPUTicks.usage(previous: before, current: [after[0]]) == nil)
        #expect(CPUTicks.usage(previous: before, current: before) == nil)
    }

    @Test func computesNetworkRateAcrossCounterWrapAndIgnoresInterfaceSwitch() {
        let before = NetworkCounters(interface: "en0", received: .max - 799, sent: 1200)
        let after = NetworkCounters(interface: "en0", received: 200, sent: 2400)
        let switched = NetworkCounters(interface: "en1", received: 200, sent: 2400)
        let reset = NetworkCounters(interface: "en0", received: 200, sent: 10)
        #expect(NetworkCounters.rate(previous: before, current: after, seconds: 2)
                == NetworkRate(receivedBytesPerSecond: 500, sentBytesPerSecond: 600))
        #expect(NetworkCounters.rate(previous: before, current: switched, seconds: 2) == nil)
        #expect(NetworkCounters.rate(previous: before, current: reset, seconds: 2) == nil)
    }

    @Test func countsPhysicalMemoryAsActiveWiredAndCompressedPages() {
        let memory = MemoryUsage(active: 10, wired: 5, compressed: 3, pageSize: 4096, totalBytes: 100_000)
        #expect(memory.usedBytes == 73_728)
        #expect(memory.totalBytes == 100_000)
    }

    @Test func alertsOncePerContinuousHighCPUWindowAndResetsAfterGaps() {
        var alert = HighCPUDetector()
        func record(_ usage: Double, at uptime: Double) -> Bool {
            alert.record(usage: usage, uptime: uptime)
        }
        var fired: [Double] = []
        for seconds in stride(from: 0, through: 32, by: 2) where record(0.91, at: Double(seconds)) {
            fired.append(Double(seconds))
        }
        #expect(fired == [30])   // raz, po 30 s

        // Przerwa w próbkowaniu (> 5 s) i spadek do 90% zerują okno.
        #expect(!record(0.95, at: 70))
        #expect(!record(0.9, at: 72))
        fired = []
        for seconds in stride(from: 74, through: 104, by: 2) where record(0.99, at: Double(seconds)) {
            fired.append(Double(seconds))
        }
        #expect(fired == [104])
    }
}
