import Foundation

enum CalendarAlert: Equatable {
    static let leadTime: TimeInterval = 10 * 60

    case upcoming(CalendarEvent)
    case ongoing(CalendarEvent)

    var event: CalendarEvent {
        switch self {
        case .upcoming(let event), .ongoing(let event): event
        }
    }

    var deadline: Date {
        switch self {
        case .upcoming(let event): event.start
        case .ongoing(let event): event.end
        }
    }

    static func select(from events: [CalendarEvent], now: Date) -> Self? {
        let timed = events.filter { !$0.isAllDay && $0.end > $0.start }
        let ongoing = timed.filter { $0.start <= now && now < $0.end }
            .min { ($0.end, $0.id) < ($1.end, $1.id) }
        if let ongoing { return .ongoing(ongoing) }

        let upcoming = timed.filter { $0.start > now && $0.start.timeIntervalSince(now) <= leadTime }
            .min { ($0.start, $0.id) < ($1.start, $1.id) }
        return upcoming.map(Self.upcoming)
    }

    static func nextBoundary(in events: [CalendarEvent], after now: Date) -> Date? {
        events.filter { !$0.isAllDay && $0.end > $0.start }.flatMap {
            [$0.start.addingTimeInterval(-leadTime), $0.start, $0.end]
        }.filter { $0 > now }.min()
    }
}
