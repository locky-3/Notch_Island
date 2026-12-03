import SwiftUI

/// Minutnik i Pomodoro. Start z menu na pasku (`startTimer`, `startPomodoro`); na wyspie widać
/// tylko trwające odliczanie z pauzą i stopem. Pomodoro przechodzi samo do kolejnej fazy.
@MainActor
@Observable
final class TimerModule: IslandModule {
    /// Instancja na wyspie; menu na pasku steruje właśnie nią.
    static let shared = TimerModule()
    static let presets = [1, 5, 10, 15, 25, 45, 60]
    static let runningKey = "running"
    static let finishedKey = "finished"

    let id = "timer"
    let name = "Minutnik"
    let systemImage = "timer"

    private(set) var state = TimerState()
    /// Odliczanie trwa albo jest wstrzymane.
    var isActive: Bool { state.status != .ready }
    var isPaused: Bool { if case .paused = state.status { true } else { false } }
    /// Moduł działa (włączony w ustawieniach); menu pokazuje start tylko wtedy.
    private(set) var isEnabled = false

    @ObservationIgnored private let activities = ActivityChannel(moduleID: "timer")
    @ObservationIgnored private let notifier: any TimerNotifying
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private var deadlineTask: Task<Void, Never>?

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    init(notifier: any TimerNotifying = SystemTimerNotifier(), settings: SettingsStore = .shared) {
        self.notifier = notifier
        self.settings = settings
    }

    deinit { deadlineTask?.cancel() }

    func start() { isEnabled = true }

    func stop() {
        cancel()
        isEnabled = false
    }

    // MARK: Sterowanie

    func startTimer(minutes: Int) {
        guard isEnabled else { return }
        var timer = TimerState(mode: .custom)
        timer.customMinutes = min(max(minutes, TimerState.minuteRange.lowerBound), TimerState.minuteRange.upperBound)
        state = timer
        begin()
    }

    func startPomodoro() {
        guard isEnabled else { return }
        state = TimerState(mode: .pomodoro)
        applyPomodoroSettings()
        begin()
    }

    /// Pauza albo wznowienie trwającego odliczania.
    func togglePause() {
        guard isEnabled, isActive else { return }
        let now = Date()
        if finish(at: now) { return }
        if state.status.deadline != nil {
            state.pause(at: now)
            cancelDeadline()
        } else {
            state.start(at: now)
            scheduleDeadline()
        }
    }

    /// Stop: odliczanie znika z wyspy.
    func cancel() {
        state.reset()
        cancelDeadline()
        activities.endAll()
    }

    private func begin() {
        notifier.prepare()
        state.start(at: Date())
        activities.end(Self.finishedKey)
        activities.show(Self.runningKey, priority: .medium, lifetime: .continuous)
        scheduleDeadline()
    }

    private func applyPomodoroSettings() {
        state.focusMinutes = settings.timerFocusMinutes
        state.shortBreakMinutes = settings.timerShortBreakMinutes
        state.longBreakMinutes = settings.timerLongBreakMinutes
    }

    private func cancelDeadline() {
        deadlineTask?.cancel()
        deadlineTask = nil
    }

    private func scheduleDeadline() {
        cancelDeadline()
        guard let deadline = state.status.deadline else { return }
        deadlineTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) } catch { return }
            guard let self, !Task.isCancelled else { return }
            if !finish(at: .now) { scheduleDeadline() }
        }
    }

    @discardableResult
    private func finish(at now: Date) -> Bool {
        guard let finished = state.finishIfDue(at: now) else { return false }
        cancelDeadline()
        notifier.finished(finished)
        activities.show(Self.finishedKey, priority: .high, lifetime: .timed(.seconds(5)))
        if state.mode == .pomodoro {
            // Kolejna faza startuje sama: na wyspie nie ma przycisku Start.
            applyPomodoroSettings()
            state.start(at: now)
            scheduleDeadline()
        } else {
            activities.end(Self.runningKey)
        }
        return true
    }

    // MARK: Widoki

    var accent: Color {
        switch state.phase {
        case .custom, .focus: .orange
        case .shortBreak, .longBreak: .green
        }
    }

    func compactWidth(for activity: Activity) -> CGFloat { 48 }

    var expandedSize: CGSize { CGSize(width: 340, height: state.mode == .pomodoro ? 92 : 80) }

    func compactLeading(for activity: Activity) -> some View {
        let finished = activity.key == Self.finishedKey
        Image(systemName: finished ? "bell.fill" : state.phase.symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(accent)
            .symbolEffect(.bounce, value: finished)
            .padding(.leading, 6)
    }

    func compactTrailing(for activity: Activity) -> some View {
        Group {
            if activity.key == Self.finishedKey {
                Text("Koniec").font(.system(size: 13, weight: .semibold))
            } else {
                TimerReadout(state: state)
                    .font(.system(size: 14, weight: .semibold))
                    .opacity(isPaused ? 0.5 : 1)
            }
        }
        .foregroundStyle(accent)
        .padding(.trailing, 4)
    }

    func expandedView() -> some View { TimerExpandedView(module: self) }
}
