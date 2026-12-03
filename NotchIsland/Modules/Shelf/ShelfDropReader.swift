import AppKit
import OSLog
import UniformTypeIdentifiers

/// Zamienia zawartość upuszczonego schowka na pliki:
/// 1. adresy plików (Finder, pulpit),
/// 2. file promises (np. obraz przeciągnięty z Safari, załącznik z Poczty) — zapisywane w `Files/`,
/// 3. sam obraz (PNG/TIFF) — zapisywany jako PNG w `Files/`.
enum ShelfDropReader {
    static let acceptedTypes: [NSPasteboard.PasteboardType] =
        [.fileURL, .png, .tiff] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    /// Zwraca `false`, gdy w schowku nie ma nic do przyjęcia. Pliki trafiają do `completion`
    /// (z flagą, czy to kopie utworzone przez półkę), być może z opóźnieniem (file promises).
    @MainActor
    static func read(
        _ pasteboard: NSPasteboard,
        into directory: URL,
        completion: @escaping @MainActor (_ urls: [URL], _ ownedCopies: Bool) -> Void
    ) -> Bool {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            completion(urls, false)
            return true
        }

        if let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
           !promises.isEmpty, ensureDirectory(directory) {
            let queue = OperationQueue()
            queue.qualityOfService = .userInitiated
            for promise in promises {
                promise.receivePromisedFiles(atDestination: directory, options: [:], operationQueue: queue) { url, error in
                    if let error {
                        Logger.shelf.error("Nie udało się odebrać pliku: \(error.localizedDescription, privacy: .public)")
                        return
                    }
                    Task { @MainActor in completion([url], true) }
                }
            }
            return true
        }

        if let image = NSImage(pasteboard: pasteboard), let url = writePNG(image, into: directory) {
            completion([url], true)
            return true
        }
        return false
    }

    /// Zapisuje obraz jako „Obraz 2026-12-03 17.40.12.png” (z numerem, gdy nazwa jest zajęta).
    static func writePNG(_ image: NSImage, into directory: URL, date: Date = .now) -> URL? {
        guard ensureDirectory(directory),
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        let stamp = date.formatted(Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            timeZone: .current,
            calendar: .current
        ))
        var url = directory.appending(path: "Obraz \(stamp).png")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appending(path: "Obraz \(stamp) \(counter).png")
            counter += 1
        }
        do {
            try png.write(to: url)
            return url
        } catch {
            Logger.shelf.error("Nie udało się zapisać obrazu: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func ensureDirectory(_ directory: URL) -> Bool {
        (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil
    }
}
