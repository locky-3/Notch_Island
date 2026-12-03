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
    private var fileDragMonitor: FileDragMonitor?
    /// Trwa przeciąganie pliku: kursorem steruje logika strefy upuszczania, nie hover.
    private var isFileDragging = false
    private var screenObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    /// Rośnie przy każdej zmianie biurka; anuluje wcześniejsze pojawianie się panelu.
    private var spaceSwitchGeneration = 0

    /// Czas przejścia między biurkami, po którym wyspa wraca.
    static let spaceSwitchDelay: TimeInterval = 0.32

    /// Wyspa ukryta, bo ekran nie ma notcha, a ustawienia każą wtedy jej nie pokazywać.
    private var isHiddenOnThisScreen = false

    init(settings: SettingsStore = .shared) {
        self.settings = settings
        model = IslandViewModel(settings: settings)
        panel = NotchPanel(contentRect: CGRect(origin: .zero, size: Self.panelSize))
        let hosting = IslandHostingView(rootView: IslandView(model: model))
        hosting.sizingOptions = []
        panel.contentView = hosting
        hosting.dropDelegate = self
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

        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.activeSpaceChanged() }
        }

        model.setModules(ModuleRegistry.makeModules())
        observeSettings()

        let tracker = MouseTracker { [weak self] point in self?.mouseMoved(to: point) }
        tracker.start()
        mouseTracker = tracker

        let dragMonitor = FileDragMonitor(
            acceptedTypes: { [weak self] in self?.acceptedDragTypes ?? [] },
            onDrag: { [weak self] point in self?.fileDragMoved(to: point) },
            onEnd: { [weak self] in self?.fileDragEnded() }
        )
        dragMonitor.start()
        fileDragMonitor = dragMonitor
        registerDragTypes()
    }

    func stop() {
        model.stopModules()
        mouseTracker?.stop()
        mouseTracker = nil
        fileDragMonitor?.stop()
        fileDragMonitor = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        panel.alphaValue = 1
        panel.orderOut(nil)
    }

    /// Panel jest na wszystkich biurkach i nie przesuwa się z nimi, więc podczas przejścia
    /// szeroka wyspa wyglądała jak czarne miejsce czekające na nowy pulpit. Chowamy ją
    /// natychmiast i pokazujemy płynnie, gdy nowe biurko już stoi.
    private func activeSpaceChanged() {
        spaceSwitchGeneration += 1
        let generation = spaceSwitchGeneration
        panel.alphaValue = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.spaceSwitchDelay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, generation == self.spaceSwitchGeneration else { return }
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.22
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    self.panel.animator().alphaValue = 1
                }
            }
        }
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
            _ = settings.disabledModuleIDs
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.updateLayout()
                self?.registerDragTypes()
                self?.observeSettings()
            }
        }
    }

    private func mouseMoved(to point: NSPoint) {
        guard let geometry, !isHiddenOnThisScreen, !isFileDragging else { return }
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

// MARK: - Przeciąganie plików na wyspę

extension NotchWindowController: IslandDropDelegate {
    /// Margines wokół rozwiniętej wyspy, w którym strefa upuszczania jeszcze się trzyma.
    private static let dropZoneMargin: CGFloat = 24
    /// Jak blisko notcha musi podjechać przeciągany plik, żeby wyspa się rozwinęła.
    private static let activationMargin = CGSize(width: 80, height: 50)

    fileprivate var acceptedDragTypes: Set<NSPasteboard.PasteboardType> {
        guard let target = model.dropTarget else { return [] }
        return Set(type(of: target).acceptedDragTypes)
    }

    /// Okno przyjmuje przeciągane typy tylko wtedy, gdy jest moduł, który je obsłuży.
    fileprivate func registerDragTypes() {
        guard let view = panel.contentView else { return }
        view.unregisterDraggedTypes()
        let types = acceptedDragTypes
        if !types.isEmpty { view.registerForDraggedTypes(Array(types)) }
    }

    fileprivate func fileDragMoved(to point: NSPoint) {
        guard let geometry, !isHiddenOnThisScreen, model.dropTarget != nil else { return }
        if !isFileDragging {
            isFileDragging = true
            model.setHovering(false)
        }

        let zone: CGRect
        if model.isFileDragNear {
            // Rozwinięta strefa trzyma się z marginesem, żeby nie migała na krawędzi.
            zone = geometry.topCenteredRect(size: model.expandedShapeSize)
                .insetBy(dx: -Self.dropZoneMargin, dy: -Self.dropZoneMargin)
        } else {
            let notch = geometry.topCenteredRect(size: model.shapeSize)
            zone = notch.insetBy(dx: -Self.activationMargin.width, dy: -Self.activationMargin.height)
        }
        let near = zone.contains(point)
        // Panel musi przyjmować zdarzenia, żeby dostać upuszczenie.
        panel.ignoresMouseEvents = !near
        model.setFileDragNear(near)
    }

    fileprivate func fileDragEnded() {
        guard isFileDragging else { return }
        isFileDragging = false
        model.setFileDragNear(false)
        // Wróć do zwykłego hovera w miejscu, gdzie puszczono przycisk.
        mouseMoved(to: NSEvent.mouseLocation)
    }

    func dropIsInsideIsland(at windowPoint: NSPoint) -> Bool {
        guard let geometry, model.isFileDragNear else { return false }
        let screenPoint = panel.convertPoint(toScreen: windowPoint)
        return geometry.topCenteredRect(size: model.shapeSize).insetBy(dx: -4, dy: -4).contains(screenPoint)
    }

    func setDropTargeted(_ targeted: Bool) {
        model.isDropTargeted = targeted
    }

    func performDrop(from pasteboard: NSPasteboard) -> Bool {
        model.acceptDrop(from: pasteboard)
    }
}

@MainActor
protocol IslandDropDelegate: AnyObject {
    func dropIsInsideIsland(at windowPoint: NSPoint) -> Bool
    func setDropTargeted(_ targeted: Bool)
    func performDrop(from pasteboard: NSPasteboard) -> Bool
}

/// Hosting wyspy: przyjmuje pierwsze kliknięcie (panel nigdy nie jest kluczowy)
/// i upuszczane pliki — ale tylko nad kształtem wyspy, nie nad pustą częścią panelu.
private final class IslandHostingView<Content: View>: NSHostingView<Content> {
    weak var dropDelegate: IslandDropDelegate?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let inside = dropDelegate?.dropIsInsideIsland(at: sender.draggingLocation) ?? false
        dropDelegate?.setDropTargeted(inside)
        return inside ? .copy : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        dropDelegate?.setDropTargeted(false)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        dropDelegate?.dropIsInsideIsland(at: sender.draggingLocation) ?? false
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        dropDelegate?.performDrop(from: sender.draggingPasteboard) ?? false
    }
}
