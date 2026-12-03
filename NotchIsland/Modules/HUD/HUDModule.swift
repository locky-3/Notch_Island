import SwiftUI

@MainActor
@Observable
final class HUDModule: IslandModule {
    let id = "hud"
    let name = "Głośność i jasność"
    let systemImage = "slider.horizontal.3"
    let permissions: [AppPermission] = [.accessibility]

    private(set) var event: HUDEvent?

    @ObservationIgnored private let service: any MediaKeyServicing
    @ObservationIgnored private let activities = ActivityChannel(moduleID: "hud")
    @ObservationIgnored private var eventTask: Task<Void, Never>?

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    init(service: any MediaKeyServicing = SystemMediaKeyService.shared) {
        self.service = service
    }

    deinit {
        eventTask?.cancel()
    }

    func start() {
        guard eventTask == nil else { return }
        let events = service.events()
        eventTask = Task { [weak self] in
            for await event in events {
                guard let self, !Task.isCancelled else { return }
                self.event = event
                // Reusing the key replaces the existing deadline in ActivityQueue.
                activities.show("level", priority: .highest, lifetime: .timed(.milliseconds(1500)))
            }
        }
        service.start()
    }

    func stop() {
        guard let eventTask else { return }
        eventTask.cancel()
        self.eventTask = nil
        service.stop()
        event = nil
        activities.endAll()
    }

    func compactLeading(for activity: Activity) -> some View {
        if let event {
            let display = HUDDisplay(event: event)
            Image(systemName: display.symbol)
                .font(.system(size: 14, weight: .semibold))
                .accessibilityLabel(display.label)
        }
    }

    func compactTrailing(for activity: Activity) -> some View {
        if let event {
            let display = HUDDisplay(event: event)
            HUDLevelBar(level: display.level)
                .accessibilityLabel(display.label)
                .accessibilityValue(display.level.formatted(.percent.precision(.fractionLength(0))))
        }
    }

    /// Po najechaniu w trakcie pokazywania paska wyspa rozwija się na tym module,
    /// więc pokazujemy ostatnią wartość zamiast pustej zakładki.
    var expandedSize: CGSize { CGSize(width: 300, height: 86) }

    func expandedView() -> some View {
        VStack(spacing: 10) {
            if let event {
                let display = HUDDisplay(event: event)
                Label(display.label, systemImage: display.symbol)
                    .font(.headline)
                HUDLevelBar(level: display.level)
                    .frame(width: 80)
                Text(display.level, format: .percent.precision(.fractionLength(0)))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: systemImage)
                    .font(.title2)
                Text("Naciśnij klawisz głośności albo jasności")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HUDDisplay {
    let symbol: String
    let label: String
    let level: Double

    init(event: HUDEvent) {
        switch event {
        case .brightness(let value):
            symbol = "sun.max"
            label = "Jasność"
            level = Self.normalized(value)
        case .volume(let value, let isMuted):
            label = isMuted ? "Głośność wyciszona" : "Głośność"
            level = isMuted ? 0 : Self.normalized(value)
            if isMuted {
                symbol = "speaker.slash"
            } else {
                switch level {
                case 0: symbol = "speaker"
                case ...0.33: symbol = "speaker.wave.1"
                case ...0.66: symbol = "speaker.wave.2"
                default: symbol = "speaker.wave.3"
                }
            }
        }
    }

    private static func normalized(_ value: Float) -> Double {
        value.isFinite ? Double(min(max(value, 0), 1)) : 0
    }
}

@MainActor
private struct HUDLevelBar: View {
    let level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let width = min(proxy.size.width, 80)
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.23))
                Capsule().fill(.primary)
                    .frame(width: width * level)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: level)
            }
            .frame(width: width, height: 6)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: 80)
        .frame(height: 6)
    }
}
