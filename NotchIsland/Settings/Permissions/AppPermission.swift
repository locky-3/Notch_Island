import AppKit
import ApplicationServices
import CoreLocation
import EventKit
import OSLog

/// Uprawnienie systemowe, którego może potrzebować moduł.
enum AppPermission: String, CaseIterable, Sendable, Identifiable {
    case accessibility
    case calendars
    case reminders
    case automation
    case location

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accessibility: "Dostępność"
        case .calendars: "Kalendarze"
        case .reminders: "Przypomnienia"
        case .automation: "Automatyzacja"
        case .location: "Lokalizacja"
        }
    }

    var systemImage: String {
        switch self {
        case .accessibility: "accessibility"
        case .calendars: "calendar"
        case .reminders: "checklist"
        case .automation: "gearshape.2"
        case .location: "location"
        }
    }

    /// Po co NotchIsland to uprawnienie — pokazywane przed systemowym pytaniem.
    var explanation: String {
        switch self {
        case .accessibility:
            "Pozwala odbierać klawisze głośności i jasności, żeby pokazać pasek na wyspie zamiast systemowego okienka. Inne klawisze nie są czytane."
        case .calendars:
            "Pozwala pokazać dzisiejsze wydarzenia i przypomnieć o spotkaniu 10 minut przed nim. Dane nie opuszczają Maca."
        case .reminders:
            "Pozwala pokazać niezakończone przypomnienia i odhaczać je z wyspy."
        case .automation:
            "Pozwala odczytać utwór i sterować odtwarzaniem w Spotify i Muzyce, gdy MediaRemote nie działa. NotchIsland nie uruchamia tych aplikacji."
        case .location:
            "Pozwala pokazać pogodę dla Twojej okolicy (dokładność ok. 3 km). Zamiast tego możesz wpisać miasto w ustawieniach."
        }
    }

    /// Klucz Info.plist wymagany przed pytaniem o zgodę (bez niego system zamyka aplikację
    /// albo ignoruje prośbę). `nil` = nie wymaga.
    var usageDescriptionKey: String? {
        switch self {
        case .accessibility: nil
        case .calendars: "NSCalendarsFullAccessUsageDescription"
        case .reminders: "NSRemindersFullAccessUsageDescription"
        case .automation: "NSAppleEventsUsageDescription"
        case .location: "NSLocationUsageDescription"
        }
    }

    var settingsURL: URL {
        let anchor = switch self {
        case .accessibility: "Privacy_Accessibility"
        case .calendars: "Privacy_Calendars"
        case .reminders: "Privacy_Reminders"
        case .automation: "Privacy_Automation"
        case .location: "Privacy_LocationServices"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }
}

enum PermissionStatus: Sendable, Equatable {
    case granted
    case denied
    case notDetermined
    /// Nie da się teraz ustalić (np. Spotify nie działa, więc nie ma kogo zapytać).
    case unknown
    /// Aplikacji brakuje opisu w Info.plist — o zgodę nie można jeszcze prosić.
    case unavailable

    var title: String {
        switch self {
        case .granted: "Przyznane"
        case .denied: "Odmówione"
        case .notDetermined: "Nie zapytano"
        case .unknown: "Sprawdzane przy użyciu"
        case .unavailable: "Niedostępne"
        }
    }
}

/// Odczyt i prośby o uprawnienia. Protokół pozwala testować onboarding bez systemu.
@MainActor
protocol PermissionChecking: AnyObject {
    func status(of permission: AppPermission) -> PermissionStatus
    /// Pokazuje systemowe pytanie (albo otwiera Ustawienia systemowe, gdy pytać się nie da).
    func request(_ permission: AppPermission) async
}

@MainActor
final class SystemPermissionChecker: PermissionChecking {
    nonisolated static let automationTargets = ["com.spotify.client", "com.apple.Music"]

    private let bundle: Bundle
    private let location = LocationAuthorizer()

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    func status(of permission: AppPermission) -> PermissionStatus {
        if let key = permission.usageDescriptionKey, bundle.object(forInfoDictionaryKey: key) == nil {
            return .unavailable
        }
        switch permission {
        case .accessibility:
            return AXIsProcessTrusted() ? .granted : .notDetermined
        case .calendars:
            return Self.status(EKEventStore.authorizationStatus(for: .event))
        case .reminders:
            return Self.status(EKEventStore.authorizationStatus(for: .reminder))
        case .automation:
            return Self.automationStatus(askIfNeeded: false)
        case .location:
            return location.status
        }
    }

    func request(_ permission: AppPermission) async {
        guard status(of: permission) != .unavailable else { return }
        switch permission {
        case .accessibility:
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            if !AXIsProcessTrustedWithOptions(options) {
                NSWorkspace.shared.open(permission.settingsURL)
            }
        case .calendars:
            // Osobny magazyn na każdą prośbę: zgoda dotyczy aplikacji, nie instancji.
            _ = try? await EKEventStore().requestFullAccessToEvents()
        case .reminders:
            _ = try? await EKEventStore().requestFullAccessToReminders()
        case .automation:
            // AEDeterminePermissionToAutomateTarget blokuje do odpowiedzi użytkownika.
            let result = await Task.detached { Self.automationStatus(askIfNeeded: true) }.value
            if result == .unknown || result == .denied {
                NSWorkspace.shared.open(permission.settingsURL)
            }
        case .location:
            await location.request()
        }
    }

    private static func status(_ status: EKAuthorizationStatus) -> PermissionStatus {
        switch status {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        case .denied, .restricted, .writeOnly: .denied
        @unknown default: .unknown
        }
    }

    /// Zgoda na Apple Events dla działającego Spotify albo Muzyki. Gdy żadne nie działa: `.unknown`
    /// (system zapyta przy pierwszym użyciu, a my nie uruchamiamy odtwarzaczy).
    nonisolated private static func automationStatus(askIfNeeded: Bool) -> PermissionStatus {
        var statuses: [PermissionStatus] = []
        for bundleID in automationTargets {
            // Własny AEDesc zamiast NSAppleEventDescriptor(bundleIdentifier:), który przy każdym
            // wywołaniu gubi 112 bajtów (wyciek w Foundation, widoczny w `leaks`).
            var target = AEDesc()
            let bytes = Array(bundleID.utf8)
            guard AECreateDesc(DescType(typeApplicationBundleID), bytes, bytes.count, &target) == noErr else { continue }
            defer { AEDisposeDesc(&target) }
            let result = AEDeterminePermissionToAutomateTarget(&target, typeWildCard, typeWildCard, askIfNeeded)
            switch Int(result) {
            case Int(noErr): statuses.append(.granted)
            case Int(errAEEventNotPermitted): statuses.append(.denied)
            case -1744: statuses.append(.notDetermined)   // errAEEventWouldRequireUserConsent
            default: break                                // procNotFound: aplikacja nie działa
            }
        }
        if statuses.contains(.granted) { return .granted }
        if statuses.contains(.denied) { return .denied }
        if statuses.contains(.notDetermined) { return .notDetermined }
        return .unknown
    }
}

/// `CLLocationManager` z prośbą o zgodę jako `async`.
@MainActor
private final class LocationAuthorizer: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuations: [CheckedContinuation<Void, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
    }

    var status: PermissionStatus {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorized: .granted
        case .notDetermined: .notDetermined
        case .denied, .restricted: .denied
        @unknown default: .unknown
        }
    }

    func request() async {
        guard manager.authorizationStatus == .notDetermined else { return }
        await withCheckedContinuation { continuation in
            continuations.append(continuation)
            manager.requestWhenInUseAuthorization()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.manager.authorizationStatus != .notDetermined else { return }
            let waiting = self.continuations
            self.continuations.removeAll()
            waiting.forEach { $0.resume() }
        }
    }
}

@MainActor
final class MockPermissionChecker: PermissionChecking {
    var statuses: [AppPermission: PermissionStatus]
    /// Status po prośbie (symulacja odpowiedzi użytkownika).
    var responses: [AppPermission: PermissionStatus] = [:]
    private(set) var requested: [AppPermission] = []

    init(statuses: [AppPermission: PermissionStatus] = [:]) {
        self.statuses = statuses
    }

    func status(of permission: AppPermission) -> PermissionStatus {
        statuses[permission] ?? .notDetermined
    }

    func request(_ permission: AppPermission) async {
        requested.append(permission)
        if let response = responses[permission] { statuses[permission] = response }
    }
}
