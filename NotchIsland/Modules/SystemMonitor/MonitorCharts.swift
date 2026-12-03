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

@MainActor
struct MonitorCharts: View {
    let readings: [MonitorReading]

    private var latest: MonitorReading? { readings.last }
    private var domain: ClosedRange<Date> {
        let end = latest?.date ?? .now
        return end.addingTimeInterval(-60)...end
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("CPU").font(.caption.weight(.semibold))
                Text(latest?.cpu.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—")
                    .font(.caption2.monospacedDigit())
                Chart(readings) { point in
                    if let cpu = point.cpu {
                        LineMark(x: .value("Czas", point.date), y: .value("CPU", cpu),
                                 series: .value("Sesja", point.session))
                            .foregroundStyle(.cyan)
                    }
                }
                .chartYScale(domain: 0.0...1.0)
                .modifier(MiniChart(domain: domain))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("RAM").font(.caption.weight(.semibold))
                Text(latest?.memory.map { bytes(Double($0.usedBytes)) } ?? "—")
                    .font(.caption2.monospacedDigit())
                Chart(readings) { point in
                    if let memory = point.memory, memory.totalBytes > 0 {
                        LineMark(x: .value("Czas", point.date),
                                 y: .value("RAM", min(1, Double(memory.usedBytes) / Double(memory.totalBytes))),
                                 series: .value("Sesja", point.session))
                            .foregroundStyle(.purple)
                    }
                }
                .chartYScale(domain: 0.0...1.0)
                .modifier(MiniChart(domain: domain))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Sieć").font(.caption.weight(.semibold))
                if let network = latest?.network {
                    HStack(spacing: 5) {
                        Text("↓ \(bytes(network.receivedBytesPerSecond))/s").foregroundStyle(.green)
                        Text("↑ \(bytes(network.sentBytesPerSecond))/s").foregroundStyle(.orange)
                    }
                    .font(.caption2.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                } else {
                    Text("—").font(.caption2)
                }
                Chart(readings) { point in
                    if let network = point.network {
                        LineMark(x: .value("Czas", point.date),
                                 y: .value("Odbiór", network.receivedBytesPerSecond),
                                 series: .value("Sesja", "RX \(point.session)"))
                            .foregroundStyle(.green)
                        LineMark(x: .value("Czas", point.date),
                                 y: .value("Wysyłanie", network.sentBytesPerSecond),
                                 series: .value("Sesja", "TX \(point.session)"))
                            .foregroundStyle(.orange)
                    }
                }
                .modifier(MiniChart(domain: domain))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bytes(_ value: Double) -> String {
        Int64(value).formatted(.byteCount(style: .memory))
    }
}

@MainActor
private struct MiniChart: ViewModifier {
    let domain: ClosedRange<Date>

    func body(content: Content) -> some View {
        content.chartXScale(domain: domain)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: 35)
    }
}
