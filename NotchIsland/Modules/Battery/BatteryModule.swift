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
        // Podłączenie ładowarki: chwila dłużej, żeby animacja ładowania zdążyła się odegrać.
        activities.show(key, priority: .high, lifetime: .timed(.seconds(key == "connected" ? 4 : 3)))
    }

    private func clearAlert() {
        if let activeAlert { activities.end(activeAlert) }
        activeAlert = nil
    }

    var expandedSize: CGSize { CGSize(width: 320, height: 72) }

    /// Pigułka jak w iPhonie: napis po lewej, procent z baterią po prawej.
    func compactWidth(for activity: Activity) -> CGFloat { 92 }

    func compactLeading(for activity: Activity) -> some View {
        HStack(spacing: 4) {
            if activity.key == "connected" {
                BounceOnAppear(systemImage: "bolt.fill").foregroundStyle(.green)
            }
            Text(title(for: activity))
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.leading, 6)
    }

    func compactTrailing(for activity: Activity) -> some View {
        let charging = activity.key == "connected"
        HStack(spacing: 6) {
            CountingPercent(value: reading?.percentage ?? 0, countsUp: charging)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color(for: activity))
            BatteryIndicator(percentage: reading?.percentage ?? 0, color: color(for: activity), isCharging: charging)
        }
        .padding(.trailing, 4)
    }

    func expandedView() -> some View {
        HStack(spacing: 16) {
            if let reading {
                BatteryIndicator(percentage: reading.percentage, color: reading.isPluggedIn ? .green : .white, scale: 2.4)
                VStack(alignment: .leading, spacing: 3) {
                    Text(reading.percentage.formatted(.percent.scale(1)))
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(status(of: reading))
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.55))
                }
            } else {
                Text("Brak danych o baterii").foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func title(for activity: Activity) -> String {
        switch activity.key {
        case "connected": "Ładowanie"
        case "critical": "Bateria krytyczna"
        default: "Niski poziom"
        }
    }

    private func status(of reading: PowerState) -> String {
        if reading.isCharging, let minutes = reading.minutesToFull {
            let time = Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
            return "Ładowanie · pełna za \(time)"
        }
        if reading.isCharging { return "Ładowanie" }
        return reading.isPluggedIn ? "Zasilacz podłączony" : "Na baterii"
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
    var scale: CGFloat = 1
    /// Animacja ładowania: wypełnienie rośnie od zera, potem bateria łagodnie pulsuje.
    var isCharging = false
    @State private var displayedCharge = 0.0
    @State private var glows = false

    var body: some View {
        // Kształt jak bateria iOS: zaokrąglona obudowa, wypełnienie w kolorze stanu.
        HStack(spacing: 1) {
            RoundedRectangle(cornerRadius: 3.5)
                .strokeBorder(color.opacity(0.45), lineWidth: 1)
                .frame(width: 24, height: 12)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color)
                        .frame(width: max(2, 20 * displayedCharge), height: 8)
                        .padding(.leading, 2)
                        .shadow(color: isCharging ? color.opacity(glows ? 0.9 : 0.2) : .clear, radius: glows ? 4 : 1)
                }
            Capsule().fill(color.opacity(0.45)).frame(width: 1.5, height: 4)
        }
        .scaleEffect(scale)
        .frame(width: 27 * scale, height: 12 * scale)
        .accessibilityLabel("Bateria")
        .onAppear { animateFill() }
        .onChange(of: percentage) { _, _ in animateFill() }
    }

    private func animateFill() {
        if isCharging {
            withAnimation(.spring(response: 0.9, dampingFraction: 0.85)) {
                displayedCharge = Double(percentage) / 100
            } completion: {
                // Pulsowanie tylko przez krótki czas pokazywania alertu.
                withAnimation(.easeInOut(duration: 0.8).repeatCount(3, autoreverses: true)) { glows = true }
            }
        } else {
            withAnimation(.easeOut(duration: 0.55)) {
                displayedCharge = Double(percentage) / 100
            }
        }
    }
}

/// Procent, który przy ładowaniu odlicza w górę od zera (cyfry się przewijają).
@MainActor
private struct CountingPercent: View {
    let value: Int
    let countsUp: Bool
    @State private var shown: Int?

    var body: some View {
        Text((shown ?? value).formatted(.percent.scale(1)))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(shown ?? value)))
            .onAppear {
                guard countsUp else { return }
                shown = 0
                withAnimation(.spring(response: 0.9, dampingFraction: 0.85)) { shown = value }
            }
            .onChange(of: value) { _, newValue in
                withAnimation(.snappy) { shown = newValue }
            }
    }
}

/// SF Symbol, który podskakuje raz, gdy się pojawi.
@MainActor
private struct BounceOnAppear: View {
    let systemImage: String
    @State private var bounced = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 12, weight: .bold))
            .symbolEffect(.bounce.up, value: bounced)
            .onAppear { bounced = true }
    }
}
