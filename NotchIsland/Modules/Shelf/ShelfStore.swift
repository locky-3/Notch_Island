import Foundation
import Observation
import OSLog

/// Zapisany element półki: bookmark pliku (security-scoped, gdy system na to pozwala).
struct ShelfRecord: Codable, Equatable, Sendable {
    let id: UUID
    var bookmark: Data
    var isSecurityScoped: Bool
    /// Plik utworzony przez półkę (obraz z przeglądarki, file promise); usuwany razem z elementem.
    var isOwnedCopy: Bool
}

/// Gdzie półka trzyma swoje dane. Protokół pozwala testom pracować w katalogu tymczasowym.
protocol ShelfPersisting: Sendable {
    /// Katalog na pliki tworzone przez półkę.
    var filesDirectory: URL { get }
    func load() -> [ShelfRecord]
    func save(_ records: [ShelfRecord])
}

/// `~/Library/Application Support/NotchIsland/Shelf/`: `shelf.json` + `Files/`.
struct FileShelfPersistence: ShelfPersisting {
    let directory: URL

    static var applicationSupport: FileShelfPersistence {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return FileShelfPersistence(directory: base.appending(path: "NotchIsland/Shelf", directoryHint: .isDirectory))
    }

    var filesDirectory: URL { directory.appending(path: "Files", directoryHint: .isDirectory) }
    private var indexURL: URL { directory.appending(path: "shelf.json") }

    func load() -> [ShelfRecord] {
        guard let data = try? Data(contentsOf: indexURL) else { return [] }
        return (try? JSONDecoder().decode([ShelfRecord].self, from: data)) ?? []
    }

    func save(_ records: [ShelfRecord]) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: indexURL, options: .atomic)
        } catch {
            Logger.shelf.error("Nie udało się zapisać półki: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension Logger {
    static let shelf = Logger(subsystem: "com.notchisland.NotchIsland", category: "Shelf")
}

/// Element półki gotowy do pokazania.
struct ShelfItem: Identifiable, Equatable, Sendable {
    let id: UUID
    let url: URL
    let isOwnedCopy: Bool

    var name: String { url.lastPathComponent }
}

/// Zawartość półki. Przeżywa restart: elementy są zapisywane jako bookmarki.
@MainActor
@Observable
final class ShelfStore {
    private(set) var items: [ShelfItem] = []

    @ObservationIgnored let persistence: any ShelfPersisting
    @ObservationIgnored private var records: [UUID: ShelfRecord] = [:]
    @ObservationIgnored private var accessedURLs: [UUID: URL] = [:]
    @ObservationIgnored private var isLoaded = false

    init(persistence: any ShelfPersisting = FileShelfPersistence.applicationSupport) {
        self.persistence = persistence
    }

    var filesDirectory: URL { persistence.filesDirectory }

    /// Wczytuje zapisane elementy. Pliki, których już nie ma, wypadają z półki.
    func load() {
        guard !isLoaded else { return }
        isLoaded = true
        var loaded: [ShelfItem] = []
        var changed = false
        for var record in persistence.load() {
            guard let (url, isStale) = Self.resolve(record), FileManager.default.fileExists(atPath: url.path) else {
                changed = true
                continue
            }
            if isStale, let fresh = Self.bookmark(for: url) {
                record.bookmark = fresh.data
                record.isSecurityScoped = fresh.isSecurityScoped
                changed = true
            }
            startAccessing(url, for: record)
            records[record.id] = record
            loaded.append(ShelfItem(id: record.id, url: url, isOwnedCopy: record.isOwnedCopy))
        }
        items = loaded
        if changed { save() }
    }

    /// Dodaje pliki na koniec półki; te, które już na niej są, pomija.
    @discardableResult
    func add(_ urls: [URL], ownedCopies: Bool = false) -> [ShelfItem] {
        load()
        let present = Set(items.map { $0.url.standardizedFileURL })
        var added: [ShelfItem] = []
        for url in urls where url.isFileURL {
            let url = url.standardizedFileURL
            guard !present.contains(url), !added.contains(where: { $0.url == url }),
                  let bookmark = Self.bookmark(for: url) else { continue }
            let record = ShelfRecord(id: UUID(), bookmark: bookmark.data, isSecurityScoped: bookmark.isSecurityScoped, isOwnedCopy: ownedCopies)
            records[record.id] = record
            startAccessing(url, for: record)
            added.append(ShelfItem(id: record.id, url: url, isOwnedCopy: ownedCopies))
        }
        guard !added.isEmpty else { return [] }
        items += added
        save()
        return added
    }

    /// Usuwa element. Plik utworzony przez półkę jest kasowany; pliki użytkownika zostają.
    func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: index)
        records[id] = nil
        if let url = accessedURLs.removeValue(forKey: id) { url.stopAccessingSecurityScopedResource() }
        if item.isOwnedCopy { try? FileManager.default.removeItem(at: item.url) }
        save()
    }

    func removeAll() {
        for item in items { remove(item.id) }
    }

    private func save() {
        persistence.save(items.compactMap { records[$0.id] })
    }

    private func startAccessing(_ url: URL, for record: ShelfRecord) {
        if record.isSecurityScoped, url.startAccessingSecurityScopedResource() {
            accessedURLs[record.id] = url
        }
    }

    /// Security-scoped bookmark, a gdy system go odmówi (aplikacja bez sandboxa
    /// i bez odpowiedniego uprawnienia): zwykły bookmark.
    private static func bookmark(for url: URL) -> (data: Data, isSecurityScoped: Bool)? {
        if let data = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
            return (data, true)
        }
        if let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            return (data, false)
        }
        Logger.shelf.error("Nie udało się zapamiętać pliku \(url.lastPathComponent, privacy: .private)")
        return nil
    }

    private static func resolve(_ record: ShelfRecord) -> (URL, Bool)? {
        var isStale = false
        let options: URL.BookmarkResolutionOptions = record.isSecurityScoped ? [.withSecurityScope, .withoutUI] : [.withoutUI]
        guard let url = try? URL(resolvingBookmarkData: record.bookmark, options: options, relativeTo: nil, bookmarkDataIsStale: &isStale) else {
            return nil
        }
        return (url.standardizedFileURL, isStale)
    }
}
