import Foundation
import Testing
@testable import NotchIsland

struct CalendarAlertTests {
    private let now = Date(timeIntervalSinceReferenceDate: 100_000)

    @Test func choosesEarliestTimedEventInsideTenMinutes() {
        let allDay = event("all-day", start: -3600, end: 3600, allDay: true)
        let past = event("past", start: -100, end: 0)
        let later = event("later", start: 600, end: 900)
        let first = event("first", start: 120, end: 600)

        #expect(CalendarAlert.select(from: [allDay, past, later, first], now: now)
                == .upcoming(first))
    }

    @Test func includesExactBoundaryAndSchedulesFutureAlert() {
        let next = event("next", start: 601, end: 1200)
        #expect(CalendarAlert.select(from: [next], now: now) == nil)
        #expect(CalendarAlert.nextBoundary(in: [next], after: now) == now.addingTimeInterval(1))
        #expect(CalendarAlert.select(from: [next], now: now.addingTimeInterval(1)) == .upcoming(next))
    }

    @Test func switchesToOngoingAtStartAndPrefersSoonestEnd() {
        let first = event("first", start: 0, end: 300)
        let overlaps = event("overlaps", start: -10, end: 420)
        let next = event("next", start: 120, end: 600)

        #expect(CalendarAlert.select(from: [next, overlaps, first], now: now) == .ongoing(first))
        #expect(CalendarAlert.select(from: [overlaps, first], now: now.addingTimeInterval(300))
                == .ongoing(overlaps))
    }

    private func event(_ id: String, start: TimeInterval, end: TimeInterval, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(identifier: id, title: id, start: now.addingTimeInterval(start),
                      end: now.addingTimeInterval(end), isAllDay: allDay, color: nil)
    }
}
