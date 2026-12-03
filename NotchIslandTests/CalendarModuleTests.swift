import Foundation
import Testing
@testable import NotchIsland

@MainActor
@Suite("Moduł Kalendarz")
struct CalendarModuleTests {
    @Test(.timeLimit(.minutes(1)))
    func upcomingMeetingShowsMediumActivityUntilStart() async {
        let service = MockCalendarService()
        let start = Date().addingTimeInterval(5 * 60)
        let meeting = CalendarEvent(identifier: "m", title: "Daily", start: start,
                                    end: start.addingTimeInterval(900), isAllDay: false, color: nil)
        service.eventList = [meeting]
        service.reminderList = [CalendarReminder(id: "r", title: "Kup mleko", canComplete: true)]
        let module = CalendarModule(service: service)
        var updates = module.activityUpdates.makeAsyncIterator()

        module.start()
        guard case .show(let activity)? = await updates.next() else {
            Issue.record("brak aktywności")
            return
        }
        #expect(activity.priority == .medium)
        #expect(activity.key == "event")
        #expect(module.alert == .upcoming(meeting))
        #expect(module.today == [meeting])
        #expect(await eventually { module.reminders.count == 1 })

        module.complete(module.reminders[0])
        #expect(module.reminders.isEmpty)

        module.stop()
        #expect(await updates.next() == .endAll)
        #expect(module.alert == nil)
    }

    @Test func allDayEventsNeverAlert() {
        let service = MockCalendarService()
        let now = Date()
        service.eventList = [CalendarEvent(identifier: "a", title: "Urlop", start: now.addingTimeInterval(-60),
                                           end: now.addingTimeInterval(86_400), isAllDay: true, color: nil)]
        let module = CalendarModule(service: service)
        module.start()
        #expect(module.alert == nil)
        #expect(module.today.count == 1)
        module.stop()
    }

    @Test func declaresCalendarPermissionsAndStartsDisabled() {
        let module = CalendarModule(service: MockCalendarService())
        #expect(module.permissions == [.calendars, .reminders])
        #expect(!module.isEnabledByDefault)
    }
}
