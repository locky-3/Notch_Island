import AppKit
import QuickLookThumbnailing
import SwiftUI

struct ShelfExpandedView: View {
    let module: ShelfModule

    var body: some View {
        let items = module.store.items
        if items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down")
                    .font(.title2)
                Text("Upuść pliki na notch")
                    .font(.callout)
                Text("Zostaną tu, dopóki ich nie usuniesz.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            )
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(items) { item in
                        ShelfItemView(item: item, module: module)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.never)
        }
    }
}

private struct ShelfItemView: View {
    let item: ShelfItem
    let module: ShelfModule

    var body: some View {
        VStack(spacing: 4) {
            ShelfThumbnail(url: item.url)
                .frame(width: 52, height: 52)
            Text(item.name)
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 68)
        }
        .contentShape(.rect)
        .help(item.name)
        // Przeciągnięcie na zewnątrz: Finder, pulpit, Mail… dostają prawdziwy plik.
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .contextMenu {
            Button("Pokaż w Finderze") { module.showInFinder(item) }
            Button("Wyślij przez AirDrop") { module.sendViaAirDrop(item) }
            Divider()
            Button("Usuń z półki", role: .destructive) { module.remove(item) }
            Button("Wyczyść półkę", role: .destructive) { module.removeAll() }
        }
    }
}

/// Miniatura z Quick Looka; do czasu jej wygenerowania ikona pliku.
private struct ShelfThumbnail: View {
    let url: URL
    @State private var thumbnail: NSImage?

    var body: some View {
        Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .scaledToFit()
            .clipShape(.rect(cornerRadius: 6))
            .task(id: url) {
                let request = QLThumbnailGenerator.Request(
                    fileAt: url,
                    size: CGSize(width: 52, height: 52),
                    scale: NSScreen.main?.backingScaleFactor ?? 2,
                    representationTypes: .thumbnail
                )
                if let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                    thumbnail = representation.nsImage
                }
            }
    }
}

#Preview("Pusta półka") {
    ShelfExpandedView(module: ShelfModule(store: ShelfStore(persistence: PreviewShelfPersistence())))
        .padding()
        .frame(width: 440, height: 110)
        .background(.black)
        .environment(\.colorScheme, .dark)
}

private struct PreviewShelfPersistence: ShelfPersisting {
    var filesDirectory: URL { FileManager.default.temporaryDirectory }
    func load() -> [ShelfRecord] { [] }
    func save(_ records: [ShelfRecord]) {}
}
