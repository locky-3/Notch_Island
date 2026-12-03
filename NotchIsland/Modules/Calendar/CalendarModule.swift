import SwiftUI

@MainActor
@Observable
final class CalendarModule: IslandModule {
    let id = "calendar"
    let name = "Kalendarz"
    let systemImage = "calendar"
    let permissions: [AppPermission] = [.calendars, .reminders]

    private(set) var today: [CalendarEvent] = []
    private(set) var reminders: [CalendarReminder] = []
    private(set) var alert: CalendarAlert?
    private(set) var hasEventAccess = false
    private(set) var hasReminderAccess = false
    private(set) var reminderError = false

    @ObservationIgnored private let service: any CalendarServicing
    @ObservationIgnored private let activities = ActivityChannel(moduleID: "calendar")
    @ObservationIgnored private var scheduledEvents: [CalendarEvent] = []
    @ObservationIgnored private var nextDay: Date?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private var reminderTask: Task<Void, Never>?
    @ObservationIgnored private var alertTask: Task<Void, Never>?

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    init(service: any CalendarServicing = SystemCalendarService()) {
        self.service = service
    }

    deinit {
        changesTask?.cancel()
        reminderTask?.cancel()
        alertTask?.cancel()
    }

    func start() {
        guard changesTask == nil else { return }
        let changes = service.changes()
        changesTask = Task { [weak self] in
            for await _ in changes {
                guard !Task.isCancelled else { return }
                self?.reload()
            }
        }
        reload()
    }

    func stop() {
        changesTask?.cancel()
        changesTask = nil
        reminderTask?.cancel()
        reminderTask = nil
        alertTask?.cancel()
        alertTask = nil
        nextDay = nil
        today = []
        reminders = []
        scheduledEvents = []
        alert = nil
        reminderError = false
        activities.endAll()
    }

    func complete(_ reminder: CalendarReminder) {
        guard changesTask != nil, reminder.canComplete else { return }
        do {
            try service.completeReminder(reminder.id)
            reminderError = false
            reminders.removeAll { $0.id == reminder.id }
            reloadReminders()
        } catch {
            reminderError = true
        }
    }

    func open(_ event: CalendarEvent) { service.openEvent(event) }

    private func reload() {
        hasEventAccess = service.hasEventAccess
        hasReminderAccess = service.hasReminderAccess
        let now = Date()
        if let day = Calendar.autoupdatingCurrent.dateInterval(of: .day, for: now) {
            nextDay = day.end
            scheduledEvents = hasEventAccess
                ? service.events(from: day.start, until: day.end.addingTimeInterval(CalendarAlert.leadTime))
                : []
            today = scheduledEvents.filter { $0.start < day.end && $0.end >= day.start }
        }
        reloadReminders()
        refreshAlert(at: now)
    }

    private func reloadReminders() {
        reminderTask?.cancel()
        guard hasReminderAccess else {
            reminders = []
            return
        }
        reminderTask = Task { [weak self, service] in
            let reminders = await service.incompleteReminders()
            guard !Task.isCancelled else { return }
            self?.reminders = reminders
        }
    }

    private func refreshAlert(at now: Date) {
        let current = CalendarAlert.select(from: scheduledEvents, now: now)
        if current != alert {
            alert = current
            if let current {
                let delay = current.deadline.timeIntervalSince(now)
                activities.show("event", priority: .medium, lifetime: .timed(.seconds(delay)))
            } else {
                activities.end("event")
            }
        }

        alertTask?.cancel()
        let boundary = CalendarAlert.nextBoundary(in: scheduledEvents, after: now)
        guard let next = [boundary, nextDay].compactMap({ $0 }).min() else { return }
        alertTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(next.timeIntervalSince(now))) } catch { return }
            guard let self, !Task.isCancelled else { return }
            let now = Date()
            if let nextDay, now >= nextDay {
                reload()
            } else {
                refreshAlert(at: now)
            }
        }
    }

    func compactLeading(for activity: Activity) -> some View {
        if let alert {
            switch alert {
            case .upcoming:
                CalendarCountdown(alert: alert)
            case .ongoing(let event):
                Circle().fill(calendarColor(event)).frame(width: 8, height: 8)
                    .accessibilityLabel("Trwa: \(event.title)")
            }
        }
    }

    func compactTrailing(for activity: Activity) -> some View {
        if let alert {
            switch alert {
            case .upcoming(let event):
                Text(event.title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .help(event.title)
                    .accessibilityHidden(true)
            case .ongoing:
                CalendarCountdown(alert: alert)
            }
        }
    }

    func expandedView() -> some View { CalendarExpandedView(module: self) }
}
