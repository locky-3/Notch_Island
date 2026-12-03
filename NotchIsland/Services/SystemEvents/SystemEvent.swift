import Foundation

/// Rodzaj zdarzenia, który użytkownik może wyłączyć w ustawieniach.
enum SystemEventKind: String, CaseIterable, Sendable, Identifiable {
    case appLaunch
    case audioDevice
    case microphone
    case camera
    case screenUnlock
    case clipboard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appLaunch: "Uruchomienie aplikacji"
        case .audioDevice: "Słuchawki i głośniki (AirPods, Bluetooth, USB)"
        case .microphone: "Mikrofon w użyciu"
        case .camera: "Kamera w użyciu"
        case .screenUnlock: "Odblokowanie ekranu"
        case .clipboard: "Kopiowanie (także haseł; treść nie jest pokazywana)"
        }
    }
}

enum ClipboardContent: Sendable, Equatable {
    case text
    case image
    case file
    /// Schowek oznaczony jako poufny (np. hasło z Passwords albo menedżera haseł).
    case password
}

enum SystemEvent: Sendable, Equatable {
    case appLaunched(name: String, bundleURL: URL?)
    case audioOutputConnected(name: String, isBluetooth: Bool)
    case microphoneInUse(Bool)
    case cameraInUse(Bool)
    case screenUnlocked
    case copied(ClipboardContent, appName: String?, bundleURL: URL?)

    var kind: SystemEventKind {
        switch self {
        case .appLaunched: .appLaunch
        case .audioOutputConnected: .audioDevice
        case .microphoneInUse: .microphone
        case .cameraInUse: .camera
        case .screenUnlocked: .screenUnlock
        case .copied: .clipboard
        }
    }
}
