import Charts
import SwiftUI

@MainActor
private struct MonitorVisibility: ViewModifier {
    let module: MonitorModule
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { module.setVisible(true, view: id) }
            .onDisappear { module.setVisible(false, view: id) }
    }
}

extension View {
    @MainActor
    func monitorVisible(_ module: MonitorModule) -> some View {
        modifier(MonitorVisibility(module: module))
    }
}

/// Trzy kafelki jak w widżetach systemu: mała etykieta, duża wartość, wygładzony wykres
/// z gradientem pod linią. Wszystko na czarnym tle wyspy, kolor tylko jako akcent.
@MainActor
struct MonitorCharts: View {
    let readings: [MonitorReading]

    private var latest: MonitorReading? { readings.last }
    private var domain: ClosedRange<Date> {
        let end = latest?.date ?? .now
        return end.addingTimeInterval(-60)...end
    }

    var body: some View {
        HStack(spacing: 10) {
            MonitorTile(label: "CPU", value: percent(latest?.cpu), detail: nil, tint: .cyan) {
                Sparkline(points: readings.compactMap { r in r.cpu.map { (r.date, $0, r.session) } },
                          domain: domain, maxValue: 1, tint: .cyan)
            }
            MonitorTile(label: "Pamięć", value: percent(memoryFraction(latest)),
                        detail: latest?.memory.map { bytes(Double($0.usedBytes)) }, tint: .purple) {
                Sparkline(points: readings.compactMap { r in memoryFraction(r).map { (r.date, $0, r.session) } },
                          domain: domain, maxValue: 1, tint: .purple)
            }
            MonitorTile(label: "Sieć", value: latest?.network.map { rate($0.receivedBytesPerSecond) } ?? "—",
                        detail: latest?.network.map { "↑ " + rate($0.sentBytesPerSecond) }, tint: .green) {
                Sparkline(points: readings.compactMap { r in r.network.map { (r.date, $0.receivedBytesPerSecond, r.session) } },
                          domain: domain, maxValue: nil, tint: .green)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func memoryFraction(_ reading: MonitorReading?) -> Double? {
        guard let memory = reading?.memory, memory.totalBytes > 0 else { return nil }
        return min(1, Double(memory.usedBytes) / Double(memory.totalBytes))
    }

    private func percent(_ value: Double?) -> String {
        value.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—"
    }

    private func bytes(_ value: Double) -> String {
        Int64(value).formatted(.byteCount(style: .memory))
    }

    private func rate(_ value: Double) -> String {
        Int64(value).formatted(.byteCount(style: .file, spellsOutZero: false)) + "/s"
    }
}

@MainActor
private struct MonitorTile<Chart: View>: View {
    let label: String
    let value: String
    let detail: String?
    let tint: Color
    @ViewBuilder let chart: Chart

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(label.uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.45))
                Spacer(minLength: 0)
                if let detail {
                    Text(detail)
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .lineLimit(1)
            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
                .animation(.smooth(duration: 0.3), value: value)
            chart
                .frame(height: 26)
                .padding(.top, 3)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

@MainActor
private struct Sparkline: View {
    let points: [(date: Date, value: Double, session: Int)]
    let domain: ClosedRange<Date>
    /// Górna granica osi; `nil` = dopasuj do danych (sieć).
    let maxValue: Double?
    let tint: Color

    var body: some View {
        Chart {
            ForEach(points.indices, id: \.self) { index in
                let point = points[index]
                AreaMark(x: .value("Czas", point.date), y: .value("Wartość", point.value),
                         series: .value("Sesja", point.session))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Czas", point.date), y: .value("Wartość", point.value),
                         series: .value("Sesja", point.session))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(tint)
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: 0...max(maxValue ?? (points.map(\.value).max() ?? 0) * 1.15, 1))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartPlotStyle { $0.clipped() }
    }
}
