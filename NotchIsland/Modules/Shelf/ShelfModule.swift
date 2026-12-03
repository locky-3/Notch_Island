import AppKit
import SwiftUI

/// Półka na pliki: upuść plik na notch, a zostanie na wyspie (także po restarcie),
/// skąd można go przeciągnąć dalej, pokazać w Finderze albo wysłać przez AirDrop.
@MainActor
@Observable
final class ShelfModule: IslandModule, IslandFileDropTarget {
    static let filesKey = "files"
    static let acceptedDragTypes = ShelfDropReader.acceptedTypes

    let id = "shelf"
    let name = "Półka"
    let systemImage = "tray.full"

    let store: ShelfStore
    @ObservationIgnored private let activities = ActivityChannel(moduleID: "shelf")
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isShowingCount = false

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    init(store: ShelfStore = ShelfStore()) {
        self.store = store
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        store.load()
        updateActivity()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        isShowingCount = false
        activities.endAll()
    }

    // MARK: Pliki

    func acceptDrop(from pasteboard: NSPasteboard) -> Bool {
        ShelfDropReader.read(pasteboard, into: store.filesDirectory) { [weak self] urls, owned in
            self?.add(urls, ownedCopies: owned)
        }
    }

    func add(_ urls: [URL], ownedCopies: Bool = false) {
        store.add(urls, ownedCopies: ownedCopies)
        updateActivity()
    }

    func remove(_ item: ShelfItem) {
        store.remove(item.id)
        updateActivity()
    }

    func removeAll() {
        store.removeAll()
        updateActivity()
    }

    func showInFinder(_ item: ShelfItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func sendViaAirDrop(_ item: ShelfItem) {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: [item.url])
    }

    /// Licznik obok notcha: ciągła aktywność o niskim priorytecie, gdy półka nie jest pusta.
    private func updateActivity() {
        guard isRunning else { return }
        let shouldShow = !store.items.isEmpty
        guard shouldShow != isShowingCount else { return }
        isShowingCount = shouldShow
        if shouldShow {
            activities.show(Self.filesKey, priority: .low, lifetime: .continuous)
        } else {
            activities.end(Self.filesKey)
        }
    }

    // MARK: Widoki

    func compactLeading(for activity: Activity) -> some View {
        Image(systemName: "tray.full.fill")
            .foregroundStyle(.white)
    }

    func compactTrailing(for activity: Activity) -> some View {
        Text(store.items.count, format: .number)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
    }

    func expandedView() -> some View {
        ShelfExpandedView(module: self)
    }
}
