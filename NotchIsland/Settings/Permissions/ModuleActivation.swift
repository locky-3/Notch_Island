import AppKit
import Observation

/// Stan uprawnień do pokazania w ustawieniach. Odświeżany przy otwarciu okna
/// i po powrocie do aplikacji (np. z Ustawień systemowych).
@MainActor
@Observable
final class PermissionCenter {
    static let shared = PermissionCenter()

    private(set) var statuses: [AppPermission: PermissionStatus] = [:]
    @ObservationIgnored let checker: any PermissionChecking
    @ObservationIgnored private var activationObserver: NSObjectProtocol?

    init(checker: any PermissionChecking = SystemPermissionChecker()) {
        self.checker = checker
        refresh()
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func status(of permission: AppPermission) -> PermissionStatus {
        statuses[permission] ?? checker.status(of: permission)
    }

    func refresh() {
        statuses = Dictionary(uniqueKeysWithValues: AppPermission.allCases.map { ($0, checker.status(of: $0)) })
    }

    func request(_ permission: AppPermission) async {
        await checker.request(permission)
        refresh()
    }

    /// Uprawnienia modułu, o które trzeba jeszcze zapytać.
    func missing(_ permissions: [AppPermission]) -> [AppPermission] {
        permissions.filter { status(of: $0) != .granted }
    }
}

/// Włączanie modułu z ustawień. Gdy moduł potrzebuje uprawnień, których nie ma, najpierw
/// pokazujemy wyjaśnienie (`pending`); o zgodę systemu prosimy dopiero po „Kontynuuj”.
@MainActor
@Observable
final class ModuleActivation {
    private(set) var pending: SettingsStore.ModuleDescriptor?
    private(set) var isRequesting = false

    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored let permissions: PermissionCenter

    init(settings: SettingsStore, permissions: PermissionCenter) {
        self.settings = settings
        self.permissions = permissions
    }

    /// Przełącznik w ustawieniach.
    func setEnabled(_ enabled: Bool, for module: SettingsStore.ModuleDescriptor) {
        guard enabled else {
            settings.setModule(module.id, enabled: false)
            return
        }
        var module = module
        if module.id == WeatherModule.identifier, case .city = WeatherSource(city: settings.weatherCity) {
            module.permissions.removeAll { $0 == .location }
        }
        if permissions.missing(module.permissions).isEmpty {
            settings.setModule(module.id, enabled: true)
        } else {
            pending = module
        }
    }

    /// Wyjaśnienie zaakceptowane: pytamy system o każde brakujące uprawnienie i włączamy moduł.
    /// Moduł działa też bez zgody (np. Dostępność da się nadać później) — stan widać w ustawieniach.
    func confirm() async {
        guard let module = pending, !isRequesting else { return }
        isRequesting = true
        for permission in permissions.missing(module.permissions) {
            await permissions.request(permission)
        }
        settings.setModule(module.id, enabled: true)
        isRequesting = false
        pending = nil
    }

    func cancel() {
        guard !isRequesting else { return }
        pending = nil
    }
}
