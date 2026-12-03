import Foundation

struct TimerState {
    enum Mode: String, CaseIterable {
        case custom = "Minutnik"
        case pomodoro = "Pomodoro"
    }

    enum Phase: String {
        case custom = "Minutnik"
        case focus = "Skupienie"
        case shortBreak = "Krótka przerwa"
        case longBreak = "Długa przerwa"

        var symbol: String {
            switch self {
            case .custom: "timer"
            case .focus: "hourglass"
            case .shortBreak, .longBreak: "cup.and.saucer"
            }
        }
    }

    enum Status: Equatable {
        case ready
        case running(until: Date)
        case paused(remaining: TimeInterval)

        var deadline: Date? {
            guard case .running(let deadline) = self else { return nil }
            return deadline
        }
    }

    static let minuteRange = 1...180

    private(set) var mode: Mode
    private(set) var phase: Phase
    private(set) var status = Status.ready
    private(set) var cycle = 1

    var customMinutes = 10
    var focusMinutes = 25
    var shortBreakMinutes = 5
    var longBreakMinutes = 15

    init(mode: Mode = .custom) {
        self.mode = mode
        phase = mode == .custom ? .custom : .focus
    }

    func remaining(at now: Date) -> TimeInterval {
        switch status {
        case .running(let deadline): max(0, deadline.timeIntervalSince(now))
        case .paused(let remaining): remaining
        case .ready: TimeInterval(boundedMinutes * 60)
        }
    }

    mutating func select(_ mode: Mode) {
        guard mode != self.mode else { return }
        self.mode = mode
        reset()
    }

    mutating func start(at now: Date) {
        guard status.deadline == nil else { return }
        status = .running(until: now.addingTimeInterval(remaining(at: now)))
    }

    mutating func pause(at now: Date) {
        guard let deadline = status.deadline, now < deadline else { return }
        status = .paused(remaining: remaining(at: now))
    }

    mutating func reset() {
        status = .ready
        cycle = 1
        phase = mode == .custom ? .custom : .focus
    }

    mutating func finishIfDue(at now: Date) -> Phase? {
        guard let deadline = status.deadline, deadline <= now else { return nil }
        let finished = phase
        status = .ready

        switch finished {
        case .custom: break
        case .focus: phase = cycle == 4 ? .longBreak : .shortBreak
        case .shortBreak:
            cycle += 1
            phase = .focus
        case .longBreak:
            cycle = 1
            phase = .focus
        }

        return finished
    }

    private var boundedMinutes: Int {
        let minutes = switch phase {
        case .custom: customMinutes
        case .focus: focusMinutes
        case .shortBreak: shortBreakMinutes
        case .longBreak: longBreakMinutes
        }
        return max(Self.minuteRange.lowerBound, min(minutes, Self.minuteRange.upperBound))
    }
}
