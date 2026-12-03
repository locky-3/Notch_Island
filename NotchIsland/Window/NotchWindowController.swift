import AppKit
import SwiftUI

/// Tworzy panel wyspy, ustawia go nad notchem i przełącza przepuszczanie kliknięć
/// w zależności od tego, czy kursor jest nad kształtem wyspy.
@MainActor
final class NotchWindowController {
    /// Rozmiar panelu: mieści rozwiniętą wyspę razem z zapasem na sprężynową animację.
    static let panelSize = CGSize(width: 640, height: 260)

    private let panel: NotchPanel
    private var geometry: NotchGeometry?
    private var mouseTracker: MouseTracker?
    private var screenObserver: NSObjectProtocol?

    init() {
        panel = NotchPanel(contentRect: CGRect(origin: .zero, size: Self.panelSize))
        let hosting = NSHostingView(rootView: NotchPlaceholderView(controller: self))
        hosting.sizingOptions = []
        panel.contentView = hosting
    }

    func start() {
        updateLayout()
        panel.orderFrontRegardless()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateLayout() }
        }

        let tracker = MouseTracker { [weak self] point in self?.mouseMoved(to: point) }
        tracker.start()
        mouseTracker = tracker
    }

    func stop() {
        mouseTracker?.stop()
        mouseTracker = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        panel.orderOut(nil)
    }

    fileprivate var notchSize: CGSize { geometry?.notchRect.size ?? NotchGeometry.virtualPillSize }

    private func updateLayout() {
        guard let screen = NotchGeometry.preferredScreen() else {
            panel.orderOut(nil)
            return
        }
        let geometry = NotchGeometry(screen: screen)
        self.geometry = geometry
        panel.setFrame(geometry.topCenteredRect(size: Self.panelSize), display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func mouseMoved(to point: NSPoint) {
        guard let geometry else { return }
        let interactive = geometry.notchRect.contains(point)
        if panel.ignoresMouseEvents == interactive {
            panel.ignoresMouseEvents = !interactive
        }
    }
}

/// Tymczasowa zawartość panelu: czarny prostokąt w miejscu notcha.
private struct NotchPlaceholderView: View {
    let controller: NotchWindowController

    var body: some View {
        Rectangle()
            .fill(.black)
            .frame(width: controller.notchSize.width, height: controller.notchSize.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
