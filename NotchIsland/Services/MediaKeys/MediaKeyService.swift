import AppKit
import CoreGraphics
import OSLog

/// Klawisze głośności i jasności. Uruchamia go moduł HUD (`start()` przy włączeniu,
/// `stop()` przy wyłączeniu); bez uruchomienia wszystkie zdarzenia idą do systemu.
@MainActor
protocol MediaKeyServicing: AnyObject {
    /// Czy zdarzenia są teraz przechwytywane (tap działa i jest uprawnienie).
    var isIntercepting: Bool { get }
    func start()
    func stop()
    /// Nowy strumień zdarzeń HUD; każdy subskrybent dostaje własny.
    func events() -> AsyncStream<HUDEvent>
}

/// Rozsyła zdarzenia do wszystkich subskrybentów.
@MainActor
final class HUDEventBroadcaster {
    private var continuations: [UUID: AsyncStream<HUDEvent>.Continuation] = [:]

    func makeStream() -> AsyncStream<HUDEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: HUDEvent.self, bufferingPolicy: .bufferingNewest(8))
        let id = UUID()
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.continuations[id] = nil }
        }
        return stream
    }

    func send(_ event: HUDEvent) {
        for continuation in continuations.values { continuation.yield(event) }
    }
}

/// Okno z instrukcją nadania uprawnienia Dostępności.
@MainActor
protocol AccessibilityOnboardingPresenting: AnyObject {
    func show()
    func close()
}

/// `CGEventTap` na zdarzenia NX_SYSDEFINED (klawisze specjalne) w sesji użytkownika.
@MainActor
final class SystemMediaKeyService: MediaKeyServicing {
    static let shared = SystemMediaKeyService()

    private(set) var isActive = false
    var isIntercepting: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    private let handler: MediaKeyHandler
    private let permission: any AccessibilityPermissionProviding
    private let onboarding: (any AccessibilityOnboardingPresenting)?
    private let broadcaster = HUDEventBroadcaster()
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private static let logger = Logger(subsystem: "com.notchisland.NotchIsland", category: "MediaKeys")

    init(
        volume: any VolumeControlling = CoreAudioVolumeController(),
        brightness: any BrightnessControlling = DisplayServicesBrightnessController(),
        permission: (any AccessibilityPermissionProviding)? = nil,
        onboarding: (any AccessibilityOnboardingPresenting)? = nil
    ) {
        handler = MediaKeyHandler(volume: volume, brightness: brightness)
        let permission = permission ?? SystemAccessibilityPermission()
        self.permission = permission
        self.onboarding = onboarding ?? (permission as? SystemAccessibilityPermission).map(AccessibilityOnboardingWindow.init)
        handler.onEvent = { [broadcaster] event in broadcaster.send(event) }
    }

    func events() -> AsyncStream<HUDEvent> {
        broadcaster.makeStream()
    }

    func start() {
        guard !isActive else { return }
        isActive = true
        if permission.isTrusted {
            installTap()
        } else {
            // O uprawnienie prosimy dopiero teraz, gdy użytkownik włączył HUD.
            onboarding?.show()
            permission.startMonitoring { [weak self] in self?.permissionGranted() }
        }
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        permission.stopMonitoring()
        onboarding?.close()
        removeTap()
    }

    private func permissionGranted() {
        Self.logger.info("Nadano uprawnienie Dostępności")
        onboarding?.close()
        guard isActive else { return }
        installTap()
    }

    // MARK: Event tap

    private func installTap() {
        guard tap == nil else { return }
        let mask = CGEventMask(1) << CGEventMask(MediaKeyPress.systemDefinedEventType)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            Self.logger.error("Nie udało się utworzyć event tapa; klawisze obsługuje system")
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        runLoopSource = source
        Self.logger.info("Event tap klawiszy specjalnych działa")
    }

    private func removeTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        runLoopSource = nil
    }

    /// Źródło tapa jest na głównej pętli, więc callback działa na głównym wątku.
    private static let callback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        // CGEvent nie jest Sendable, ale nie opuszcza głównego wątku: callback i obsługa
        // działają synchronicznie na głównej pętli.
        nonisolated(unsafe) let sendableEvent = event
        nonisolated(unsafe) let serviceInfo = userInfo
        let consume = MainActor.assumeIsolated {
            Unmanaged<SystemMediaKeyService>.fromOpaque(serviceInfo).takeUnretainedValue()
                .shouldConsume(type: type, event: sendableEvent)
        }
        return consume ? nil : Unmanaged.passUnretained(event)
    }

    /// `true` = zjedz zdarzenie (obsłużyliśmy je sami).
    private func shouldConsume(type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // System wyłącza tap, gdy callback był za wolny; włączamy go z powrotem.
            Self.logger.notice("System wyłączył event tap (\(type.rawValue)); włączam ponownie")
            if let tap, isActive { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        default:
            break
        }

        guard type.rawValue == MediaKeyPress.systemDefinedEventType,
              let press = Self.press(from: event) else {
            return false
        }
        return handler.handle(press) == .consume
    }

    private static func press(from event: CGEvent) -> MediaKeyPress? {
        guard let nsEvent = NSEvent(cgEvent: event),
              nsEvent.type == .systemDefined,
              nsEvent.subtype.rawValue == MediaKeyPress.auxControlButtonsSubtype else { return nil }
        return MediaKeyPress(data1: nsEvent.data1, flags: event.flags)
    }
}

/// Atrapa do podglądów i testów modułu HUD.
@MainActor
final class MockMediaKeyService: MediaKeyServicing {
    private(set) var isIntercepting = false
    private let broadcaster = HUDEventBroadcaster()

    func start() { isIntercepting = true }
    func stop() { isIntercepting = false }
    func events() -> AsyncStream<HUDEvent> { broadcaster.makeStream() }

    /// Wysyła zdarzenie, jakby użytkownik nacisnął klawisz.
    func send(_ event: HUDEvent) { broadcaster.send(event) }
}
