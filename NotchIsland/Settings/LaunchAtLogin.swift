import Observation
import OSLog
import ServiceManagement

/// Start przy logowaniu. Stan pochodzi z systemu, nie z naszych ustawień: użytkownik może go
/// też zmienić w Ustawieniach systemowych → Ogólne → Rzeczy otwierane podczas logowania.
@MainActor
protocol LaunchAtLoginControlling: AnyObject {
    var isEnabled: Bool { get }
    /// System wymaga potwierdzenia w Ustawieniach systemowych.
    var requiresApproval: Bool { get }
    func setEnabled(_ enabled: Bool) throws
    func openSystemSettings()
}

@MainActor
@Observable
final class LaunchAtLogin: LaunchAtLoginControlling {
    static let shared = LaunchAtLogin()

    private(set) var status: SMAppService.Status = SMAppService.mainApp.status
    private(set) var lastError: String?

    var isEnabled: Bool { status == .enabled || status == .requiresApproval }
    var requiresApproval: Bool { status == .requiresApproval }

    func refresh() {
        status = SMAppService.mainApp.status
    }

    func setEnabled(_ enabled: Bool) throws {
        defer { refresh() }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            Logger(subsystem: "com.notchisland.NotchIsland", category: "LaunchAtLogin")
                .error("Nie udało się zmienić startu przy logowaniu: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
