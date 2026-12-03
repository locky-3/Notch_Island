import SwiftUI

@MainActor
struct TimerReadout: View {
    let state: TimerState

    var body: some View {
        Group {
            if let deadline = state.status.deadline {
                TimelineView(.periodic(from: deadline.addingTimeInterval(-ceil(state.remaining(at: .now))), by: 1)) {
                    readout(at: $0.date)
                }
            } else {
                readout(at: .now)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
    }

    private func readout(at now: Date) -> Text {
        let seconds = Int(ceil(state.remaining(at: now)))
        return Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
    }
}

@MainActor
struct TimerExpandedView: View {
    let module: TimerModule

    private var state: TimerState { module.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                Picker("Tryb", selection: Binding(get: { state.mode }, set: { module.selectMode($0) })) {
                    ForEach(TimerState.Mode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 170)
                .disabled(state.status != .ready)

                Spacer(minLength: 4)
                Button(toggleLabel) { module.toggle() }
                    .buttonStyle(.borderedProminent)
                Button("Reset") { module.reset() }
            }

            HStack(spacing: 12) {
                TimerReadout(state: state).font(.system(.title2, design: .rounded).weight(.semibold))
                if state.mode == .pomodoro {
                    Text("\(state.phase.rawValue) · Cykl \(state.cycle)/4")
                        .foregroundStyle(.secondary)
                }
            }

            Group {
                if state.mode == .custom {
                    HStack {
                        minutesField("Czas", for: \.customMinutes)
                        Menu("Presety") {
                            ForEach([5, 10, 25, 45], id: \.self) { minutes in
                                Button("\(minutes) min") { module.setMinutes(minutes, for: \.customMinutes) }
                            }
                        }
                        .fixedSize()
                    }
                } else {
                    HStack(spacing: 12) {
                        minutesField("Skupienie", for: \.focusMinutes)
                        minutesField("Krótka przerwa", for: \.shortBreakMinutes)
                        minutesField("Długa przerwa", for: \.longBreakMinutes)
                    }
                }
            }
            .disabled(state.status != .ready)
        }
        .font(.callout)
        .controlSize(.small)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var toggleLabel: String {
        switch state.status {
        case .ready: "Start"
        case .running: "Pauza"
        case .paused: "Wznów"
        }
    }

    private func minutesField(_ label: String, for field: WritableKeyPath<TimerState, Int>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Stepper(value: Binding(
                get: { state[keyPath: field] },
                set: { module.setMinutes($0, for: field) }
            ), in: TimerState.minuteRange) {
                Text("\(state[keyPath: field]) min")
                    .monospacedDigit()
            }
            .fixedSize()
            .accessibilityLabel("\(label) w minutach")
        }
    }
}
