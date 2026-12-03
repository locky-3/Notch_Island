import AppKit
import EventKit

struct CalendarEvent: Identifiable, Equatable, Sendable {
    let identifier: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: CGColor?

    var id: String { "\(identifier)|\(start.timeIntervalSinceReferenceDate)" }
}

struct CalendarReminder: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let canComplete: Bool
}

@MainActor
protocol CalendarServicing: AnyObject {
    var hasEventAccess: Bool { get }
    var hasReminderAccess: Bool { get }
    func changes() -> AsyncStream<Void>
    func events(from start: Date, until end: Date) -> [CalendarEvent]
    func incompleteReminders() async -> [CalendarReminder]
    func completeReminder(_ id: String) throws
    func openEvent(_ event: CalendarEvent)
}

@MainActor
final class SystemCalendarService: CalendarServicing {
    private lazy var store = EKEventStore()

    // The shared module onboarding requests full access before enabling this module.
    var hasEventAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var hasReminderAccess: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    func changes() -> AsyncStream<Void> {
        let changes = NotificationCenter.default.notifications(named: .EKEventStoreChanged)
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                for await _ in changes {
                    continuation.yield(())
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func events(from start: Date, until end: Date) -> [CalendarEvent] {
        guard hasEventAccess else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).compactMap { event in
            guard event.status != .canceled, let identifier = event.eventIdentifier,
                  let start = event.startDate, let end = event.endDate else { return nil }

            return CalendarEvent(
                identifier: identifier, title: event.title ?? "Wydarzenie bez tytułu",
                start: start, end: end, isAllDay: event.isAllDay, color: event.calendar.cgColor
            )
        }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    func incompleteReminders() async -> [CalendarReminder] {
        guard hasReminderAccess else { return [] }
        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: nil, calendars: nil
        )
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                let result = (reminders ?? []).map {
                    CalendarReminder(id: $0.calendarItemIdentifier, title: $0.title ?? "Przypomnienie bez tytułu",
                                     canComplete: $0.calendar.allowsContentModifications)
                }
                continuation.resume(returning: result)
            }
        }
    }

    func completeReminder(_ id: String) throws {
        guard hasReminderAccess, let reminder = store.calendarItem(withIdentifier: id) as? EKReminder,
              reminder.calendar.allowsContentModifications else {
            throw CocoaError(.fileWriteNoPermission)
        }
        reminder.isCompleted = true
        try store.save(reminder, commit: true)
    }

    func openEvent(_ event: CalendarEvent) {
        var url = URLComponents()
        url.scheme = "ical"
        url.host = "ekevent"
        url.path = "/\(event.identifier)"
        url.queryItems = [URLQueryItem(name: "method", value: "show"), URLQueryItem(name: "options", value: "more")]
        if let eventURL = url.url, NSWorkspace.shared.open(eventURL) { return }
        if let calendar = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: calendar, configuration: .init())
        }
    }
}

@MainActor
final class MockCalendarService: CalendarServicing {
    var hasEventAccess = true
    var hasReminderAccess = true
    var eventList: [CalendarEvent] = []
    var reminderList: [CalendarReminder] = []

    private let updates = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))

    func changes() -> AsyncStream<Void> { updates.stream }

    func events(from start: Date, until end: Date) -> [CalendarEvent] {
        eventList.filter { $0.end > start && $0.start < end }
    }

    func incompleteReminders() async -> [CalendarReminder] { reminderList }

    func completeReminder(_ id: String) throws {
        reminderList.removeAll { $0.id == id }
        updates.continuation.yield(())
    }

    func openEvent(_ event: CalendarEvent) {}
}
