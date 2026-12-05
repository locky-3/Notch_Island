import AppKit
import SwiftUI

/// Jak pokazać zdarzenie: ikona (aplikacji albo SF Symbol), krótki tekst obok notcha, opis.
struct EventPresentation {
    enum Icon: Equatable {
        case app(URL)
        case symbol(String, Color)
        /// Kłódka, która się otwiera (animacja odblokowania).
        case unlock
    }

    let icon: Icon
    let compactText: String?
    let title: String
    let subtitle: String?

    init(_ event: SystemEvent) {
        switch event {
        case .appLaunched(let name, let url):
            icon = url.map(Icon.app) ?? .symbol("app.fill", .white)
            compactText = name
            title = name
            subtitle = "Uruchomiono"
        case .audioOutputConnected(let name, let bluetooth):
            icon = .symbol(Self.audioSymbol(name: name, bluetooth: bluetooth), .white)
            compactText = "Połączono"
            title = name
            subtitle = "Połączono"
        case .screenUnlocked:
            icon = .unlock
            compactText = nil
            title = "Odblokowano"
            subtitle = nil
        case .copied(let content, let appName, let url):
            let fallback: Icon = .symbol("doc.on.clipboard.fill", .white)
            switch content {
            case .password:
                icon = .symbol("key.fill", .yellow)
                compactText = "Hasło"
                title = "Skopiowano hasło"
            case .text:
                icon = url.map(Icon.app) ?? fallback
                compactText = "Skopiowano"
                title = "Skopiowano tekst"
            case .image:
                icon = url.map(Icon.app) ?? fallback
                compactText = "Skopiowano"
                title = "Skopiowano obraz"
            case .file:
                icon = url.map(Icon.app) ?? fallback
                compactText = "Skopiowano"
                title = "Skopiowano plik"
            }
            subtitle = appName.map { "z aplikacji \($0)" }
        case .microphoneInUse(let inUse):
            icon = .symbol("mic.fill", .orange)
            compactText = nil
            title = inUse ? "Mikrofon w użyciu" : "Mikrofon wyłączony"
            subtitle = nil
        case .cameraInUse(let inUse):
            icon = .symbol("video.fill", .green)
            compactText = nil
            title = inUse ? "Kamera w użyciu" : "Kamera wyłączona"
            subtitle = nil
        }
    }

    /// Zdarzenie pokazywane jako krótka karta pod notchem (z nazwą), a nie obok niego.
    var isAlert: Bool { compactText != nil }

    static let alertHeight: CGFloat = 54
    static let alertIconSize: CGFloat = 32
    static var alertTitleFont: NSFont { .systemFont(ofSize: 14, weight: .semibold) }
    static var alertSubtitleFont: NSFont { .systemFont(ofSize: 11.5, weight: .medium) }

    /// Rozmiar karty: marginesy wyspy, ikona, odstęp i dłuższa z dwóch linijek.
    var alertSize: CGSize {
        let title = (title as NSString).size(withAttributes: [.font: Self.alertTitleFont]).width
        let subtitle = ((subtitle ?? "") as NSString).size(withAttributes: [.font: Self.alertSubtitleFont]).width
        let width = 2 * IslandMetrics.expandedPadding + Self.alertIconSize + 12 + ceil(max(title, subtitle)) + 10
        // Dolną granicę i tak wyznacza wyspa (notch z polami compact), więc krótka nazwa
        // daje wąską kartę zamiast pustej połowy.
        return CGSize(width: min(max(width, 240), 380), height: Self.alertHeight)
    }

    /// Czcionka napisu obok notcha; z niej liczymy szerokość pola.
    static var compactFont: NSFont { .systemFont(ofSize: 13, weight: .semibold) }
    /// Odstęp treści od zaokrąglonych krawędzi wyspy.
    static let compactEdgeInset: CGFloat = 9

    /// Pole obok notcha dopasowane do napisu: krótka nazwa to wąska pigułka, a nie
    /// stała szerokość z pustą przerwą w środku.
    static func compactSideWidth(for text: String?) -> CGFloat {
        guard let text else { return IslandMetrics.compactSideWidth }
        let textWidth = (text as NSString).size(withAttributes: [.font: compactFont]).width
        let width = ceil(textWidth) + compactEdgeInset + 2 + 8
        return min(max(width, 52), 132)
    }

    static func audioSymbol(name: String, bluetooth: Bool) -> String {
        let lowercased = name.lowercased()
        if lowercased.contains("airpods max") { return "airpodsmax" }
        if lowercased.contains("airpods pro") { return "airpodspro" }
        if lowercased.contains("airpods") { return "airpods" }
        if lowercased.contains("beats") { return "beats.headphones" }
        return bluetooth ? "headphones" : "hifispeaker.fill"
    }
}

/// Ikona zdarzenia, która wskakuje sprężyście; kłódka przy odblokowaniu się otwiera.
@MainActor
struct EventIcon: View {
    let presentation: EventPresentation
    let size: CGFloat
    @State private var appeared = false

    var body: some View {
        Group {
            switch presentation.icon {
            case .app(let url):
                Image(nsImage: AppIconCache.icon(for: url))
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .frame(width: size, height: size)
                    .shadow(color: .white.opacity(0.08), radius: 3)
            case .symbol(let name, let color):
                Image(systemName: name)
                    .font(.system(size: size * 0.75, weight: .semibold))
                    .foregroundStyle(color)
                    .symbolEffect(.bounce, value: appeared)
            case .unlock:
                Image(systemName: appeared ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: size * 0.75, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        // Wejście jak w Dynamic Island: ikona „wskakuje” z rozmycia z lekkim odbiciem,
        // gdy wyspa jeszcze się rozszerza.
        .scaleEffect(appeared ? 1 : 0.55)
        .blur(radius: appeared ? 0 : 4)
        .opacity(appeared ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.62).delay(0.04)) { appeared = true }
        }
    }
}

/// Napis obok notcha: wjeżdża z rozmycia tuż po ikonie.
@MainActor
struct EventLabel: View {
    let text: String
    @State private var appeared = false

    var body: some View {
        Text(text)
            .font(Font(EventPresentation.compactFont))
            .lineLimit(1)
            .truncationMode(.tail)
            .minimumScaleFactor(0.85)
            .offset(x: appeared ? 0 : 6)
            .blur(radius: appeared ? 0 : 3)
            .opacity(appeared ? 1 : 0)
            .onAppear {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.85).delay(0.1)) { appeared = true }
            }
    }
}

/// Ikony aplikacji wczytane raz (widok compact przelicza się przy każdej klatce animacji).
@MainActor
enum AppIconCache {
    private static var icons: [URL: NSImage] = [:]

    static func icon(for url: URL) -> NSImage {
        if let icon = icons[url] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        if icons.count > 32 { icons.removeAll() }
        icons[url] = icon
        return icon
    }
}

@MainActor
struct PrivacyIcons: View {
    let microphone: Bool
    let camera: Bool

    var body: some View {
        HStack(spacing: 4) {
            if camera { Image(systemName: "video.fill").foregroundStyle(.green) }
            if microphone { Image(systemName: "mic.fill").foregroundStyle(.orange) }
        }
        .font(.system(size: 11, weight: .semibold))
    }
}

@MainActor
struct SystemEventExpandedView: View {
    let module: SystemEventsModule

    var body: some View {
        HStack(spacing: 12) {
            if let event = module.lastEvent {
                let presentation = EventPresentation(event)
                // Stałe miejsce na ikonę: długi napis nie może jej ścisnąć ani przesunąć.
                EventIcon(presentation: presentation, size: EventPresentation.alertIconSize)
                    .frame(width: EventPresentation.alertIconSize, height: EventPresentation.alertIconSize)
                    .id(module.eventCount)
                VStack(alignment: .leading, spacing: 1) {
                    Text(presentation.title)
                        .font(Font(EventPresentation.alertTitleFont))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let subtitle = presentation.subtitle {
                        Text(subtitle)
                            .font(Font(EventPresentation.alertSubtitleFont))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                }
                // Napis bierze resztę szerokości karty i skraca się wielokropkiem.
                .layoutPriority(1)
                .id(module.eventCount)
                .transition(.islandContent)
            }
            if module.isMicrophoneInUse || module.isCameraInUse {
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    if module.isCameraInUse { Label("Kamera", systemImage: "video.fill").foregroundStyle(.green) }
                    if module.isMicrophoneInUse { Label("Mikrofon", systemImage: "mic.fill").foregroundStyle(.orange) }
                }
                .font(.system(size: 12, weight: .medium))
            }
        }
        // Krótki napis: ikona z tekstem wyśrodkowane, jak alerty Dynamic Island.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
