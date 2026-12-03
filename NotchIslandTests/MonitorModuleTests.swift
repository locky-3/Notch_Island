import Foundation
import Testing
@testable import NotchIsland

@MainActor
@Suite("Moduł Monitor systemu")
struct MonitorModuleTests {
    private func snapshot(_ uptime: TimeInterval, busy: UInt32, idle: UInt32, received: UInt32) -> SystemStatsSnapshot {
        SystemStatsSnapshot(
            date: Date(timeIntervalSinceReferenceDate: uptime), uptime: uptime,
            cpu: [CPUTicks(user: busy, system: 0, nice: 0, idle: idle)],
            memory: MemoryUsage(active: 1, wired: 1, compressed: 0, pageSize: 4096, totalBytes: 16_384),
            network: NetworkCounters(interface: "en0", received: received, sent: 0)
        )
    }

    @Test(.timeLimit(.minutes(1)))
    func samplesOnlyWhileVisible() async {
        let service = MockSystemStatsService(snapshots: [
            snapshot(100, busy: 0, idle: 0, received: 0),
            snapshot(102, busy: 30, idle: 70, received: 2000)
        ])
        let module = MonitorModule(service: service)
        module.start()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(module.readings.isEmpty)   // nikt nie patrzy: brak próbkowania

        let view = UUID()
        module.setVisible(true, view: view)
        #expect(await eventually(timeout: .seconds(5)) { module.readings.count == 2 })
        #expect(module.readings.last?.cpu == 0.3)
        #expect(module.readings.last?.network?.receivedBytesPerSecond == 1000)

        module.setVisible(false, view: view)
        module.stop()
        #expect(module.readings.isEmpty)
    }

    @Test func isOptIn() {
        let module = MonitorModule(service: MockSystemStatsService(snapshots: []))
        #expect(module.permissions.isEmpty)
        #expect(!module.isEnabledByDefault)
    }

    @Test func readsRealSystemStats() async throws {
        let first = try #require(await SystemStatsService().sample())
        try await Task.sleep(for: .milliseconds(200))
        let second = try #require(await SystemStatsService().sample())
        #expect(!first.cpu.isEmpty)
        let usage = try #require(CPUTicks.usage(previous: first.cpu, current: second.cpu))
        #expect((0...1).contains(usage))
        let memory = try #require(second.memory)
        #expect(memory.usedBytes > 0 && memory.usedBytes <= memory.totalBytes)
    }
}
