import AppKit
import OSLog
import UserNotifications

@MainActor
protocol TimerNotifying: AnyObject {
    func prepare()
    func finished(_ phase: TimerState.Phase)
}

@MainActor
final class SystemTimerNotifier: NSObject, TimerNotifying, UNUserNotificationCenterDelegate {
    private lazy var center = UNUserNotificationCenter.current()
    private var authorization: Task<Bool, Never>?
    private static let logger = Logger(subsystem: "com.notchisland.NotchIsland", category: "Timer")

    func prepare() {
        guard authorization == nil else { return }
        center.delegate = self
        authorization = Task { [center] in
            (try? await center.requestAuthorization(options: .alert)) ?? false
        }
    }

    func finished(_ phase: TimerState.Phase) {
        NSSound.beep()
        let content = UNMutableNotificationContent()
        content.title = "Koniec odliczania"
        content.body = switch phase {
        case .custom: "Minutnik zakończył odliczanie."
        case .focus: "Sesja skupienia zakończona. Czas na przerwę."
        case .shortBreak, .longBreak: "Przerwa zakończona. Możesz rozpocząć kolejną sesję."
        }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)

        Task { [center, authorization] in
            // Let an initial authorization prompt settle before re-reading settings.
            _ = await authorization?.value
            // Wersja z callbackiem: `UNNotificationSettings` nie jest `Sendable` w starszych SDK.
            let status = await withCheckedContinuation { continuation in
                center.getNotificationSettings { continuation.resume(returning: $0.authorizationStatus) }
            }
            guard status == .authorized || status == .provisional else {
                return
            }
            do {
                try await center.add(request)
            } catch {
                Self.logger.error("Timer notification failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}

@MainActor
final class MockTimerNotifier: TimerNotifying {
    private(set) var prepared = false
    private(set) var finishedPhases: [TimerState.Phase] = []

    func prepare() { prepared = true }
    func finished(_ phase: TimerState.Phase) { finishedPhases.append(phase) }
}
