import AppKit
import ApplicationServices
import Observation

/// Uprawnienie Dostępności (wymagane przez event tap, który zjada klawisze).
@MainActor
protocol AccessibilityPermissionProviding: AnyObject {
    var isTrusted: Bool { get }
    /// Dopisuje aplikację do listy w Ustawieniach systemowych (systemowy monit).
    func requestAccess()
    /// Czeka na nadanie uprawnienia bez restartu aplikacji.
    func startMonitoring(onGranted: @escaping @MainActor () -> Void)
    func stopMonitoring()
}

@MainActor
@Observable
final class SystemAccessibilityPermission: AccessibilityPermissionProviding {
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    private(set) var isTrusted = AXIsProcessTrusted()

    @ObservationIgnored private var onGranted: (@MainActor () -> Void)?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var observer: NSObjectProtocol?

    func requestAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
    }

    func openSystemSettings() {
        NSWorkspace.shared.open(Self.settingsURL)
    }

    func startMonitoring(onGranted: @escaping @MainActor () -> Void) {
        self.onGranted = onGranted
        if refresh() { return }

        // System rozsyła to powiadomienie przy zmianie listy Dostępności…
        if observer == nil {
            observer = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name("com.apple.accessibility.api"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                // …ale AXIsProcessTrusted bywa aktualne dopiero chwilę później.
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(300))
                    _ = self?.refresh()
                }
            }
        }
        // …a gdyby nie przyszło: sprawdzanie co 1 s, tylko dopóki czekamy na zgodę.
        if pollTask == nil {
            pollTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard let self, !Task.isCancelled else { return }
                    if self.refresh() { return }
                }
            }
        }
    }

    func stopMonitoring() {
        onGranted = nil
        pollTask?.cancel()
        pollTask = nil
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
        observer = nil
    }

    /// Odświeża stan; gdy uprawnienie właśnie nadano, kończy monitorowanie i woła `onGranted`.
    @discardableResult
    private func refresh() -> Bool {
        isTrusted = AXIsProcessTrusted()
        guard isTrusted, let onGranted else { return isTrusted }
        stopMonitoring()
        onGranted()
        return true
    }
}

@MainActor
final class MockAccessibilityPermission: AccessibilityPermissionProviding {
    var isTrusted: Bool
    private(set) var requestCount = 0
    private var onGranted: (@MainActor () -> Void)?

    init(isTrusted: Bool) {
        self.isTrusted = isTrusted
    }

    func requestAccess() { requestCount += 1 }
    func startMonitoring(onGranted: @escaping @MainActor () -> Void) { self.onGranted = onGranted }
    func stopMonitoring() { onGranted = nil }

    /// Symuluje włączenie przełącznika w Ustawieniach systemowych.
    func grant() {
        isTrusted = true
        let callback = onGranted
        onGranted = nil
        callback?()
    }
}
