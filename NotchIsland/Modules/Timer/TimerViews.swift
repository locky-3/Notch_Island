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
        .contentTransition(.numericText(countsDown: true))
    }

    private func readout(at now: Date) -> Text {
        let seconds = Int(ceil(state.remaining(at: now)))
        let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Text(Duration.seconds(seconds).formatted(.time(pattern: pattern)))
    }
}

/// Trwające odliczanie: faza, duży czas i dwa okrągłe przyciski jak w minutniku iOS.
@MainActor
struct TimerExpandedView: View {
    let module: TimerModule

    private var state: TimerState { module.state }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                TimerReadout(state: state)
                    .font(.system(size: 34, weight: .light, design: .rounded))
                    .foregroundStyle(module.accent)
                    .opacity(module.isPaused ? 0.6 : 1)
                if state.mode == .pomodoro {
                    HStack(spacing: 5) {
                        ForEach(1...4, id: \.self) { cycle in
                            Circle()
                                .fill(cycle <= state.cycle ? module.accent : .white.opacity(0.2))
                                .frame(width: 6, height: 6)
                        }
                    }
                }
            }
            Spacer(minLength: 0)

            Button(action: module.cancel) {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold))
                    .frame(width: 42, height: 42)
                    .background(.white.opacity(0.16), in: .circle)
            }
            .buttonStyle(.island(size: 44))
            .accessibilityLabel("Zatrzymaj")

            Button(action: module.togglePause) {
                Image(systemName: module.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(module.accent)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 42, height: 42)
                    .background(module.accent.opacity(0.22), in: .circle)
            }
            .buttonStyle(.island(size: 44))
            .accessibilityLabel(module.isPaused ? "Wznów" : "Wstrzymaj")
        }
        .frame(maxHeight: .infinity)
        .opacity(module.isActive ? 1 : 0.5)
    }

    private var title: String {
        switch state.phase {
        case .custom: module.isPaused ? "Minutnik · pauza" : "Minutnik"
        case .focus, .shortBreak, .longBreak:
            "\(state.phase.rawValue) · \(state.cycle)/4" + (module.isPaused ? " · pauza" : "")
        }
    }
}
