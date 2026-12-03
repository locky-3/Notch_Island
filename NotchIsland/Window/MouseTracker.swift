import AppKit

/// Śledzi położenie kursora w całym systemie bez uprawnień Dostępności
/// (globalne monitory zdarzeń myszy ich nie wymagają). Wywołuje `onMove` na głównym wątku.
@MainActor
final class MouseTracker {
    private var monitors: [Any] = []
    private let onMove: @MainActor (NSPoint) -> Void

    private static let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]

    init(onMove: @escaping @MainActor (NSPoint) -> Void) {
        self.onMove = onMove
    }

    func start() {
        guard monitors.isEmpty else { return }
        // Monitor globalny widzi zdarzenia trafiające do innych aplikacji, lokalny — do naszych okien.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: Self.mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.report() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: Self.mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.report() }
            return event
        }) {
            monitors.append(local)
        }
        report()
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    private func report() {
        onMove(NSEvent.mouseLocation)
    }
}
