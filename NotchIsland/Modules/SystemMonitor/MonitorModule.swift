import SwiftUI

struct MonitorReading: Identifiable {
    let date: Date
    let uptime: TimeInterval
    let session: Int
    let cpu: Double?
    let memory: MemoryUsage?
    let network: NetworkRate?

    var id: TimeInterval { uptime }
}

@MainActor
@Observable
final class MonitorModule: IslandModule {
    let id = "monitor"
    let name = "Monitor systemu"
    let systemImage = "waveform.path.ecg"
    /// Stały licznik CPU zajmuje miejsce obok notcha, więc wyspa przestaje się zwijać.
    /// Dlatego moduł trzeba włączyć samemu w ustawieniach.
    let isEnabledByDefault = false

    private(set) var readings: [MonitorReading] = []

    @ObservationIgnored private let service: any SystemStatsServicing
    @ObservationIgnored private let activities = ActivityChannel(moduleID: "monitor")
    @ObservationIgnored private var visibleViews: Set<UUID> = []
    @ObservationIgnored private var samplingTask: Task<Void, Never>?
    @ObservationIgnored private var alertTask: Task<Void, Never>?
    @ObservationIgnored private var previous: SystemStatsSnapshot?
    @ObservationIgnored private var detector = HighCPUDetector()
    @ObservationIgnored private var enabled = false
    @ObservationIgnored private var session = 0

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    init(service: any SystemStatsServicing = SystemStatsService()) {
        self.service = service
    }

    deinit {
        samplingTask?.cancel()
        alertTask?.cancel()
    }

    func start() {
        guard !enabled else { return }
        enabled = true
        activities.show("cpu", priority: .low, lifetime: .continuous)
        updateSampling()
    }

    func stop() {
        enabled = false
        alertTask?.cancel()
        alertTask = nil
        updateSampling()
        readings.removeAll()
        activities.endAll()
    }

    func setVisible(_ visible: Bool, view: UUID) {
        if visible { visibleViews.insert(view) } else { visibleViews.remove(view) }
        updateSampling()
    }

    private func updateSampling() {
        guard enabled, !visibleViews.isEmpty || alertTask != nil else {
            samplingTask?.cancel()
            samplingTask = nil
            resetBaseline()
            return
        }
        guard samplingTask == nil else { return }

        samplingTask = Task { [weak self, service] in
            while !Task.isCancelled {
                let snapshot = await service.sample()
                guard !Task.isCancelled else { return }
                if let snapshot {
                    self?.record(snapshot)
                } else {
                    self?.resetBaseline()
                }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    private func resetBaseline() {
        previous = nil
        detector = HighCPUDetector()
        session += 1
    }

    private func record(_ snapshot: SystemStatsSnapshot) {
        if let previous, snapshot.uptime <= previous.uptime || snapshot.uptime - previous.uptime > 5 {
            resetBaseline()
        }
        let cpu = previous.flatMap { CPUTicks.usage(previous: $0.cpu, current: snapshot.cpu) }
        let network: NetworkRate?
        if let previous, let before = previous.network, let current = snapshot.network {
            network = NetworkCounters.rate(previous: before, current: current, seconds: snapshot.uptime - previous.uptime)
        } else {
            network = nil
        }
        readings.removeAll { $0.uptime < snapshot.uptime - 60 }
        readings.append(MonitorReading(
            date: snapshot.date, uptime: snapshot.uptime, session: session,
            cpu: cpu, memory: snapshot.memory, network: network
        ))
        previous = snapshot
        if detector.record(usage: cpu, uptime: snapshot.uptime) { showAlert() }
    }

    private func showAlert() {
        activities.show("highCPU", priority: .high, lifetime: .timed(.seconds(5)))
        alertTask?.cancel()
        alertTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            alertTask = nil
            updateSampling()
        }
    }

    func compactWidth(for activity: Activity) -> CGFloat {
        activity.key == "highCPU" ? 56 : 46
    }

    var expandedSize: CGSize { CGSize(width: 420, height: 96) }

    func compactLeading(for activity: Activity) -> some View {
        Image(systemName: activity.key == "highCPU" ? "exclamationmark.triangle.fill" : "cpu")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(activity.key == "highCPU" ? .orange : .white.opacity(0.85))
            .symbolEffect(.pulse, isActive: activity.key == "highCPU")
            .padding(.leading, 8)
            .monitorVisible(self)
    }

    func compactTrailing(for activity: Activity) -> some View {
        let cpu = readings.last?.cpu
        let percentage = cpu?.formatted(.percent.precision(.fractionLength(0)))
        return Text(percentage ?? "—")
            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle((cpu ?? 0) > 0.8 ? .orange : .white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .contentTransition(.numericText())
            .animation(.smooth(duration: 0.3), value: percentage)
            .padding(.trailing, 8)
            .accessibilityLabel("Procesor: \(percentage ?? "brak danych")")
            .monitorVisible(self)
    }

    func expandedView() -> some View {
        MonitorCharts(readings: readings).monitorVisible(self)
    }
}
