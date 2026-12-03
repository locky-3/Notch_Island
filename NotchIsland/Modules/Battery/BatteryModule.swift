import SwiftUI

@MainActor
@Observable
final class BatteryModule: IslandModule {
    let id = "battery"
    let name = "Bateria"
    let systemImage = "battery.100percent"

    private let service: any PowerService
    private var reading: PowerState?
    @ObservationIgnored private let activities = ActivityChannel(moduleID: "battery")
    @ObservationIgnored private var activeAlert: String?
    @ObservationIgnored private var isRunning = false

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    init(service: any PowerService = SystemPowerService()) {
        self.service = service
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        service.start { [weak self] reading in self?.update(reading) }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        service.stop()
        reading = nil
        activeAlert = nil
        activities.endAll()
    }

    private func update(_ newReading: PowerState?) {
        let before = reading
        reading = newReading
        guard let before, let newReading else {
            clearAlert()
            return
        }

        if newReading.isPluggedIn {
            if !before.isPluggedIn { showAlert("connected") }
            return
        }

        if before.isPluggedIn { clearAlert() }
        if newReading.percentage <= 10 && (before.isPluggedIn || before.percentage > 10) {
            showAlert("critical")
        } else if newReading.percentage <= 20 && (before.isPluggedIn || before.percentage > 20) {
            showAlert("low")
        }
    }

    private func showAlert(_ key: String) {
        clearAlert()
        activeAlert = key
        activities.show(key, priority: .high, lifetime: .timed(.seconds(3)))
    }

    private func clearAlert() {
        if let activeAlert { activities.end(activeAlert) }
        activeAlert = nil
    }

    func compactLeading(for activity: Activity) -> some View {
        BatteryIndicator(percentage: reading?.percentage ?? 0, color: color(for: activity))
    }

    func compactTrailing(for activity: Activity) -> some View {
        Text((reading?.percentage ?? 0).formatted(.percent.scale(1)))
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(color(for: activity))
    }

    func expandedView() -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let reading {
                LabeledContent("Poziom baterii", value: reading.percentage.formatted(.percent.scale(1)))
                LabeledContent("Zasilanie", value: reading.isPluggedIn ? "Zasilacz" : "Bateria")
                LabeledContent("Stan", value: reading.isCharging ? "Ładowanie" : "Bez ładowania")
                if let minutes = reading.minutesToFull {
                    LabeledContent("Do pełnego naładowania", value: "\(minutes) min")
                }
            } else {
                Text("Brak danych o baterii").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func color(for activity: Activity) -> Color {
        switch activity.key {
        case "connected": .green
        case "critical": .red
        default: .orange
        }
    }
}

@MainActor
private struct BatteryIndicator: View {
    let percentage: Int
    let color: Color
    @State private var displayedCharge = 0.0

    var body: some View {
        HStack(spacing: 1) {
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(color, lineWidth: 1)
                .frame(width: 19, height: 11)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(color)
                        .frame(width: 15 * displayedCharge, height: 7)
                        .padding(.leading, 2)
                }
            Capsule().fill(color).frame(width: 2, height: 4)
        }
        .accessibilityLabel("Bateria")
        .onAppear { animateFill() }
        .onChange(of: percentage) { _, _ in animateFill() }
    }

    private func animateFill() {
        withAnimation(.easeOut(duration: 0.55)) {
            displayedCharge = Double(percentage) / 100
        }
    }
}
