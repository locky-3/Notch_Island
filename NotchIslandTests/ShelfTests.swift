import AppKit
import Testing
@testable import NotchIsland

/// Katalog tymczasowy z plikami do testów półki.
struct TemporaryFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "NotchIslandTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func file(_ name: String, contents: String = "test") throws -> URL {
        let file = url.appending(path: name)
        try Data(contents.utf8).write(to: file)
        return file.standardizedFileURL
    }

    func persistence() -> FileShelfPersistence {
        FileShelfPersistence(directory: url.appending(path: "Shelf", directoryHint: .isDirectory))
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

@Suite("DragSessionTracker")
struct DragSessionTrackerTests {
    private let accepted: Set<NSPasteboard.PasteboardType> = [.fileURL, .png]

    /// Przebieg przeciągania: kolejne (changeCount, typy) → wyniki `dragged` i `mouseUp`.
    private func run(
        mouseDown: Int?,
        drags: [(Int, [NSPasteboard.PasteboardType])]
    ) -> (drags: [Bool], mouseUp: Bool) {
        var tracker = DragSessionTracker()
        if let mouseDown { tracker.mouseDown(changeCount: mouseDown) }
        let results = drags.map { count, types in
            tracker.dragged(changeCount: count, types: { types }, accepted: accepted)
        }
        return (results, tracker.mouseUp())
    }

    @Test func newFileDragIsRecognised() {
        // Najpierw schowek jeszcze stary, potem nowy z plikiem; raz rozpoznane zostaje.
        let result = run(mouseDown: 5, drags: [(5, [.fileURL]), (6, [.fileURL]), (6, [])])
        #expect(result.drags == [false, true, true])
        #expect(result.mouseUp)
    }

    @Test func staleFileContentDoesNotCount() {
        // Zwykłe przeciąganie (np. zaznaczanie tekstu): schowek się nie zmienia.
        let result = run(mouseDown: 9, drags: Array(repeating: (9, [.fileURL]), count: 5))
        #expect(result.drags == Array(repeating: false, count: 5))
        #expect(!result.mouseUp)
    }

    @Test func otherTypesAreIgnored() {
        let result = run(mouseDown: 1, drags: [(2, [.string])])
        #expect(result.drags == [false])
        #expect(!result.mouseUp)
    }

    @Test func dragWithoutMouseDownIsIgnored() {
        let result = run(mouseDown: nil, drags: [(3, [.fileURL])])
        #expect(result.drags == [false])
    }
}

@MainActor
@Suite("ShelfStore")
struct ShelfStoreTests {
    @Test func addsFilesOnceAndSurvivesRestart() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let a = try folder.file("a.txt")
        let b = try folder.file("b.pdf")

        let store = ShelfStore(persistence: folder.persistence())
        store.load()
        #expect(store.add([a, b]).count == 2)
        #expect(store.add([a]).isEmpty)   // już jest
        #expect(store.add([URL(string: "https://example.com/x.png")!]).isEmpty)   // nie plik

        let restarted = ShelfStore(persistence: folder.persistence())
        restarted.load()
        #expect(restarted.items.map(\.url) == [a, b])
        #expect(restarted.items.map(\.name) == ["a.txt", "b.pdf"])
    }

    @Test func missingFilesDisappearOnLoad() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let keep = try folder.file("keep.txt")
        let gone = try folder.file("gone.txt")
        let store = ShelfStore(persistence: folder.persistence())
        store.add([keep, gone])
        try FileManager.default.removeItem(at: gone)

        let restarted = ShelfStore(persistence: folder.persistence())
        restarted.load()
        #expect(restarted.items.map(\.url) == [keep])
        #expect(folder.persistence().load().count == 1)   // indeks też wyczyszczony
    }

    @Test func removingKeepsUserFilesButDeletesOwnedCopies() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let user = try folder.file("user.txt")
        let copy = try folder.file("copy.png")
        let store = ShelfStore(persistence: folder.persistence())
        let userItem = try #require(store.add([user]).first)
        let copyItem = try #require(store.add([copy], ownedCopies: true).first)

        store.remove(userItem.id)
        store.remove(copyItem.id)
        #expect(store.items.isEmpty)
        #expect(FileManager.default.fileExists(atPath: user.path))
        #expect(!FileManager.default.fileExists(atPath: copy.path))
    }
}

@MainActor
@Suite("ShelfDropReader")
struct ShelfDropReaderTests {
    @Test func readsFileURLs() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let file = try folder.file("doc.txt")
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects([file as NSURL])

        var received: ([URL], Bool)?
        #expect(ShelfDropReader.read(pasteboard, into: folder.url) { received = ($0, $1) })
        #expect(received?.0.map(\.standardizedFileURL) == [file])
        #expect(received?.1 == false)
    }

    @Test func savesDroppedImageAsPNG() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let image = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { rect in
            NSColor.systemRed.setFill()
            rect.fill()
            return true
        }
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects([image])

        let files = folder.url.appending(path: "Files", directoryHint: .isDirectory)
        var received: ([URL], Bool)?
        #expect(ShelfDropReader.read(pasteboard, into: files) { received = ($0, $1) })
        let url = try #require(received?.0.first)
        #expect(received?.1 == true)
        #expect(url.pathExtension == "png")
        #expect(url.lastPathComponent.hasPrefix("Obraz "))
        #expect(NSImage(contentsOf: url) != nil)
    }

    @Test func rejectsPlainText() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("tekst", forType: .string)
        #expect(!ShelfDropReader.read(pasteboard, into: folder.url) { _, _ in })
    }

    @Test func imageNamesDoNotCollide() throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let image = NSImage(size: NSSize(width: 2, height: 2), flipped: false) { _ in true }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try #require(ShelfDropReader.writePNG(image, into: folder.url, date: date))
        let second = try #require(ShelfDropReader.writePNG(image, into: folder.url, date: date))
        #expect(first != second)
        #expect(second.lastPathComponent.hasSuffix(" 2.png"))
    }
}

@MainActor
@Suite("Półka na wyspie")
struct ShelfIslandTests {
    @Test func countActivityFollowsShelfContent() async throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let module = ShelfModule(store: ShelfStore(persistence: folder.persistence()))
        let model = IslandViewModel(settings: .ephemeral())
        model.setModules([module])
        #expect(model.state == .collapsed)

        module.add([try folder.file("a.txt")])
        #expect(await eventually { model.currentActivity?.key == ShelfModule.filesKey })
        #expect(model.state == .compact)

        module.removeAll()
        #expect(await eventually { model.state == .collapsed })
        model.stopModules()
    }

    @Test func fileDragNearNotchExpandsOntoShelf() async throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let shelf = ShelfModule(store: ShelfStore(persistence: folder.persistence()))
        let model = IslandViewModel(settings: .ephemeral())
        model.setModules([DemoModule(), shelf])
        #expect(model.dropTarget === shelf)

        model.setFileDragNear(true)
        #expect(model.state == .expanded)
        #expect(model.selectedModuleID == "shelf")
        model.setFileDragNear(false)
        #expect(model.state != .expanded)
        model.stopModules()
    }

    @Test func noDropTargetWhenShelfIsDisabled() async throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let settings = SettingsStore.ephemeral()
        settings.setModule("shelf", enabled: false)
        let model = IslandViewModel(settings: settings)
        model.setModules([ShelfModule(store: ShelfStore(persistence: folder.persistence()))])

        #expect(model.dropTarget == nil)
        model.setFileDragNear(true)
        #expect(model.state == .collapsed)
        model.stopModules()
    }

    @Test func dropOnIslandLandsOnShelf() async throws {
        let folder = try TemporaryFolder()
        defer { folder.remove() }
        let shelf = ShelfModule(store: ShelfStore(persistence: folder.persistence()))
        let model = IslandViewModel(settings: .ephemeral())
        model.setModules([shelf])
        let file = try folder.file("drop.txt")
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects([file as NSURL])

        #expect(model.acceptDrop(from: pasteboard))
        #expect(shelf.store.items.map(\.url) == [file])
        model.stopModules()
    }
}
