import Foundation

struct CPUTicks: Sendable {
    let user: UInt32
    let system: UInt32
    let nice: UInt32
    let idle: UInt32

    static func usage(previous: [Self], current: [Self]) -> Double? {
        guard previous.count == current.count else { return nil }
        var busy: UInt64 = 0
        var idle: UInt64 = 0

        for (before, after) in zip(previous, current) {
            busy += UInt64(after.user &- before.user)
                + UInt64(after.system &- before.system)
                + UInt64(after.nice &- before.nice)
            idle += UInt64(after.idle &- before.idle)
        }

        let total = busy + idle
        return total > 0 ? Double(busy) / Double(total) : nil
    }
}

struct MemoryUsage: Sendable {
    let usedBytes: UInt64
    let totalBytes: UInt64

    init(active: UInt64, wired: UInt64, compressed: UInt64, pageSize: UInt64, totalBytes: UInt64) {
        self.totalBytes = totalBytes
        usedBytes = (active + wired + compressed) * pageSize
    }
}

struct NetworkRate: Equatable, Sendable {
    let receivedBytesPerSecond: Double
    let sentBytesPerSecond: Double
}

struct NetworkCounters: Sendable {
    let interface: String
    let received: UInt32
    let sent: UInt32

    static func rate(previous: Self, current: Self, seconds: TimeInterval) -> NetworkRate? {
        guard previous.interface == current.interface, seconds > 0,
              let received = delta(before: previous.received, after: current.received),
              let sent = delta(before: previous.sent, after: current.sent) else { return nil }

        return NetworkRate(receivedBytesPerSecond: Double(received) / seconds,
                           sentBytesPerSecond: Double(sent) / seconds)
    }

    private static func delta(before: UInt32, after: UInt32) -> UInt32? {
        if after >= before { return after - before }
        // A drop near the counter boundary is a wrap. Other drops restart
        // the baseline, for example when an interface is reconfigured.
        guard before > UInt32.max / 2, after < UInt32.max / 2 else { return nil }
        return after &- before
    }
}

struct SystemStatsSnapshot: Sendable {
    let date: Date
    let uptime: TimeInterval
    let cpu: [CPUTicks]
    let memory: MemoryUsage?
    let network: NetworkCounters?
}
