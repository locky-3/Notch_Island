import SwiftUI

@MainActor
@Observable
final class TimerModule: IslandModule {
    let id = "timer"
    let name = "Minutnik"
    let systemImage = "timer"

    private(set) var state = TimerState()

    @ObservationIgnored private let activities = ActivityChannel(moduleID: "timer")
    @ObservationIgnored private let notifier: any TimerNotifying
    @ObservationIgnored private var deadlineTask: Task<Void, Never>?
    @ObservationIgnored private var enabled = false

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    init(notifier: any TimerNotifying = SystemTimerNotifier()) {
        self.notifier = notifier
    }

    deinit { deadlineTask?.cancel() }

    func start() { enabled = true }

    func stop() {
        let now = Date()
        if state.finishIfDue(at: now) == nil { state.pause(at: now) }
        enabled = false
        cancelDeadline()
        activities.endAll()
    }

    func selectMode(_ mode: TimerState.Mode) {
        guard state.status == .ready, state.mode != mode else { return }
        state.select(mode)
        activities.end("finished")
    }

    func setMinutes(_ minutes: Int, for field: WritableKeyPath<TimerState, Int>) {
        guard state.status == .ready else { return }
        let range = TimerState.minuteRange
        state[keyPath: field] = min(max(minutes, range.lowerBound), range.upperBound)
    }

    func toggle() {
        guard enabled else { return }
        let now = Date()
        if finish(at: now) { return }
        if state.status.deadline != nil {
            state.pause(at: now)
            cancelDeadline()
            activities.end("running")
        } else {
            notifier.prepare()
            state.start(at: now)
            activities.end("finished")
            activities.show("running", priority: .low, lifetime: .continuous)
            scheduleDeadline()
        }
    }

    func reset() {
        state.reset()
        cancelDeadline()
        activities.endAll()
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
        activities.end("running")
        activities.show("finished", priority: .high, lifetime: .timed(.seconds(5)))
        notifier.finished(finished)
        return true
    }

    func compactLeading(for activity: Activity) -> some View {
        Image(systemName: activity.key == "finished" ? "bell.fill" : state.phase.symbol)
            .foregroundStyle(activity.key == "finished" ? .green : .white)
    }

    func compactTrailing(for activity: Activity) -> some View {
        if activity.key == "finished" {
            Text("Koniec").font(.caption2.weight(.semibold))
        } else {
            TimerReadout(state: state)
                .font(.caption2.weight(.semibold))
                .minimumScaleFactor(0.65)
        }
    }

    func expandedView() -> some View { TimerExpandedView(module: self) }
}
