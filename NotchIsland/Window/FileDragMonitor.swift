import AppKit

/// Rozpoznaje, czy bieżące przeciąganie myszą niesie pliki (albo obraz), i to bez uprawnień:
/// przy wciśnięciu przycisku zapamiętuje licznik zmian schowka `.drag`, a gdy licznik się
/// zmieni w trakcie przeciągania, sprawdza typy w schowku. Stara zawartość schowka po
/// wcześniejszym przeciąganiu nie jest więc brana za nową.
struct DragSessionTracker {
    private var changeCountAtMouseDown: Int?
    private(set) var isCarryingFiles = false
    private var isClassified = false

    mutating func mouseDown(changeCount: Int) {
        changeCountAtMouseDown = changeCount
        isCarryingFiles = false
        isClassified = false
    }

    /// Zwraca `true`, gdy to przeciąganie niesie akceptowane typy.
    mutating func dragged(changeCount: Int, types: () -> [NSPasteboard.PasteboardType], accepted: Set<NSPasteboard.PasteboardType>) -> Bool {
        guard !isClassified, let start = changeCountAtMouseDown else { return isCarryingFiles }
        guard changeCount != start else { return false }
        isClassified = true
        isCarryingFiles = types().contains { accepted.contains($0) }
        return isCarryingFiles
    }

    /// Koniec przeciągania. Zwraca, czy niosło pliki.
    mutating func mouseUp() -> Bool {
        defer {
            changeCountAtMouseDown = nil
            isCarryingFiles = false
            isClassified = false
        }
        return isCarryingFiles
    }
}

/// Globalny i lokalny monitor przeciągania plików po ekranie.
@MainActor
final class FileDragMonitor {
    private var monitors: [Any] = []
    private var tracker = DragSessionTracker()
    private let pasteboard = NSPasteboard(name: .drag)
    private let acceptedTypes: () -> Set<NSPasteboard.PasteboardType>
    private let onDrag: @MainActor (NSPoint) -> Void
    private let onEnd: @MainActor () -> Void

    init(
        acceptedTypes: @escaping () -> Set<NSPasteboard.PasteboardType>,
        onDrag: @escaping @MainActor (NSPoint) -> Void,
        onEnd: @escaping @MainActor () -> Void
    ) {
        self.acceptedTypes = acceptedTypes
        self.onDrag = onDrag
        self.onEnd = onEnd
    }

    func start() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handle(type) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handle(type) }
            return event
        }) {
            monitors.append(local)
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    private func handle(_ type: NSEvent.EventType) {
        switch type {
        case .leftMouseDown:
            tracker.mouseDown(changeCount: pasteboard.changeCount)
        case .leftMouseDragged:
            let pasteboard = pasteboard
            let carrying = tracker.dragged(
                changeCount: pasteboard.changeCount,
                types: { pasteboard.types ?? [] },
                accepted: acceptedTypes()
            )
            if carrying { onDrag(NSEvent.mouseLocation) }
        case .leftMouseUp:
            if tracker.mouseUp() { onEnd() }
        default:
            break
        }
    }
}
