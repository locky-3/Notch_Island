import Foundation

struct HighCPUDetector {
    private var startedAt: TimeInterval?
    private var lastSample: TimeInterval?
    private var didAlert = false

    mutating func record(usage: Double?, uptime: TimeInterval) -> Bool {
        if let lastSample, uptime <= lastSample || uptime - lastSample > 5 {
            self = Self()
        }
        guard let usage, usage > 0.9 else {
            self = Self()
            return false
        }

        lastSample = uptime
        if startedAt == nil { startedAt = uptime }
        guard let startedAt, !didAlert, uptime - startedAt >= 30 else { return false }
        didAlert = true
        return true
    }
}
