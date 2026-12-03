import SwiftUI

@MainActor
func calendarColor(_ event: CalendarEvent) -> Color {
    event.color.map(Color.init(cgColor:)) ?? .accentColor
}

@MainActor
struct CalendarCountdown: View {
    let alert: CalendarAlert

    var body: some View {
        let remaining = max(0, alert.deadline.timeIntervalSinceNow)
        let anchor = alert.deadline.addingTimeInterval(-ceil(remaining / 60) * 60)
        TimelineView(.periodic(from: anchor, by: 60)) { context in
            let minutes = Int(ceil(max(0, alert.deadline.timeIntervalSince(context.date)) / 60))
            Group {
                switch alert {
                case .upcoming:
                    Text("Za \(minutes)m")
                        .accessibilityLabel("Za \(minutes) min: \(alert.event.title)")
                case .ongoing:
                    Text("\(minutes) min")
                        .accessibilityLabel("Do końca: \(minutes) min")
                }
            }
            .font(.caption2.weight(.medium).monospacedDigit())
            .lineLimit(1)
        }
    }
}

@MainActor
struct CalendarExpandedView: View {
    let module: CalendarModule

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                Text("Dzisiejsze wydarzenia").font(.headline)
                if !module.hasEventAccess {
                    Text("Brak dostępu do kalendarzy").foregroundStyle(.secondary)
                } else if module.today.isEmpty {
                    Text("Brak wydarzeń").foregroundStyle(.secondary)
                } else {
                    ForEach(module.today) { event in
                        Button { module.open(event) } label: {
                            HStack(spacing: 7) {
                                Circle().fill(calendarColor(event)).frame(width: 7, height: 7)
                                if event.isAllDay {
                                    Text("Cały dzień").foregroundStyle(.secondary)
                                } else {
                                    Text(event.start, format: .dateTime.hour().minute()).foregroundStyle(.secondary)
                                }
                                Text(event.title).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .help("Otwórz w Kalendarzu")
                    }
                }

                Text("Przypomnienia").font(.headline)
                if !module.hasReminderAccess {
                    Text("Brak dostępu do przypomnień").foregroundStyle(.secondary)
                } else if module.reminders.isEmpty {
                    Text("Brak otwartych przypomnień").foregroundStyle(.secondary)
                } else {
                    ForEach(module.reminders) { reminder in
                        Button { module.complete(reminder) } label: {
                            Label(reminder.title, systemImage: "circle").lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .disabled(!reminder.canComplete)
                        .help("Oznacz jako ukończone")
                    }
                }
                if module.reminderError {
                    Text("Nie udało się odhaczyć przypomnienia.").foregroundStyle(.orange)
                }
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
