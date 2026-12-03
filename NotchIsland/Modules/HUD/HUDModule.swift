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

    /// Pola obok notcha szersze niż domyślne: ikona po lewej, pasek z marginesem po prawej,
    /// żeby nie dochodził do zaokrąglonej krawędzi wyspy.
    func compactWidth(for activity: Activity) -> CGFloat { 68 }

    func compactLeading(for activity: Activity) -> some View {
        Group {
            if let event {
                let display = HUDDisplay(event: event)
                Image(systemName: display.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 20, alignment: .center)
                    .accessibilityLabel(display.label)
            }
        }
        .padding(.leading, 12)
    }

    func compactTrailing(for activity: Activity) -> some View {
        Group {
            if let event {
                let display = HUDDisplay(event: event)
                HUDLevelBar(level: display.level, height: 5)
                    .frame(width: 42)
                    .accessibilityLabel(display.label)
                    .accessibilityValue(display.level.formatted(.percent.precision(.fractionLength(0))))
            }
        }
        .padding(.trailing, 14)
    }

    /// Po najechaniu w trakcie pokazywania paska wyspa rozwija się na tym module.
    var expandedSize: CGSize { CGSize(width: 320, height: 58) }

    func expandedView() -> some View {
        HStack(spacing: 12) {
            if let event {
                let display = HUDDisplay(event: event)
                Image(systemName: display.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 26)
                HUDLevelBar(level: display.level, height: 6)
                Text(display.level, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .frame(width: 40, alignment: .trailing)
            } else {
                Image(systemName: systemImage)
                Text("Naciśnij klawisz głośności albo jasności")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.white)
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
    var height: CGFloat = 6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                Capsule().fill(.white)
                    .frame(width: max(height, proxy.size.width * level))
                    .opacity(level > 0 ? 1 : 0)
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: level)
        }
        .frame(height: height)
    }
}
