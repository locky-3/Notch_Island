import AppKit
import SwiftUI

/// Tworzy panel wyspy, ustawia go nad notchem i przełącza przepuszczanie kliknięć
/// w zależności od tego, czy kursor jest nad kształtem wyspy.
@MainActor
final class NotchWindowController {
    /// Rozmiar panelu: mieści rozwiniętą wyspę razem z zapasem na sprężynową animację.
    static let panelSize = CGSize(width: 640, height: 260)

    let model: IslandViewModel
    private let settings: SettingsStore

    private let panel: NotchPanel
    private var geometry: NotchGeometry?
    private var mouseTracker: MouseTracker?
    private var screenObserver: NSObjectProtocol?

    /// Wyspa ukryta, bo ekran nie ma notcha, a ustawienia każą wtedy jej nie pokazywać.
    private var isHiddenOnThisScreen = false

    init(settings: SettingsStore = .shared) {
        self.settings = settings
        model = IslandViewModel(settings: settings)
        panel = NotchPanel(contentRect: CGRect(origin: .zero, size: Self.panelSize))
        let hosting = FirstMouseHostingView(rootView: IslandView(model: model))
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

        model.setModules(ModuleRegistry.makeModules())
        observeSettings()

        let tracker = MouseTracker { [weak self] point in self?.mouseMoved(to: point) }
        tracker.start()
        mouseTracker = tracker
    }

    func stop() {
        model.stopModules()
        mouseTracker?.stop()
        mouseTracker = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        panel.orderOut(nil)
    }

    private func updateLayout() {
        guard let screen = NotchGeometry.preferredScreen() else {
            panel.orderOut(nil)
            return
        }
        let geometry = NotchGeometry(screen: screen)
        self.geometry = geometry
        model.updateGeometry(geometry)
        panel.setFrame(geometry.topCenteredRect(size: Self.panelSize), display: true)

        isHiddenOnThisScreen = !geometry.hasNotch && !settings.showOnScreensWithoutNotch
        if isHiddenOnThisScreen {
            panel.ignoresMouseEvents = true
            model.setHovering(false)
            panel.orderOut(nil)
        } else if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    private func observeSettings() {
        withObservationTracking {
            _ = settings.showOnScreensWithoutNotch
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.updateLayout()
                self?.observeSettings()
            }
        }
    }

    private func mouseMoved(to point: NSPoint) {
        guard let geometry, !isHiddenOnThisScreen else { return }
        // Obszar sięga 1 pt ponad ekran: kursor dociśnięty do górnej krawędzi ma y == maxY,
        // a CGRect.contains nie obejmuje górnej krawędzi.
        var area = geometry.topCenteredRect(size: model.shapeSize)
        area.size.height += 1
        let inside = area.contains(point)
        if panel.ignoresMouseEvents == inside {
            panel.ignoresMouseEvents = !inside
        }
        model.setHovering(inside)
    }
}

/// Panel nigdy nie staje się kluczowy, więc pierwsze kliknięcie musi od razu trafiać do przycisków.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
