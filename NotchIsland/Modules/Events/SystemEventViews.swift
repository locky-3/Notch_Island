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
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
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
        // Bez własnego pojawiania się od zera: ikona wchodzi razem z treścią wyspy,
        // a potem tylko podskakuje (wcześniej przez chwilę była pusta czarna wyspa).
        .scaleEffect(appeared ? 1 : 0.85)
        .onAppear {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { appeared = true }
        }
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
        HStack(spacing: 14) {
            if let event = module.lastEvent {
                let presentation = EventPresentation(event)
                EventIcon(presentation: presentation, size: 44)
                    .id(module.eventCount)
                VStack(alignment: .leading, spacing: 2) {
                    Text(presentation.title)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    if let subtitle = presentation.subtitle {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            if module.isMicrophoneInUse || module.isCameraInUse {
                VStack(alignment: .trailing, spacing: 4) {
                    if module.isCameraInUse { Label("Kamera", systemImage: "video.fill").foregroundStyle(.green) }
                    if module.isMicrophoneInUse { Label("Mikrofon", systemImage: "mic.fill").foregroundStyle(.orange) }
                }
                .font(.system(size: 12, weight: .medium))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
