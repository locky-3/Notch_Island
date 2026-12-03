import SwiftUI

@MainActor
struct MusicArtwork: View, Equatable {
    let artwork: NowPlayingArtwork?
    let size: CGFloat

    var body: some View {
        Group {
            switch artwork {
            case .url(let url):
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            case .data(let data):
                if let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    placeholder
                }
            case nil:
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.24))
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        ZStack {
            Color.white.opacity(0.13)
            Image(systemName: "music.note").font(.system(size: size * 0.48))
        }
    }
}

@MainActor
struct MusicVisualizer: View {
    let isPlaying: Bool
    var tint: Color = .white
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VisualizerBars(isAnimating: isPlaying && !reduceMotion, color: NSColor(tint))
            .frame(width: VisualizerBarsView.width, height: VisualizerBarsView.height)
            .accessibilityHidden(true)
    }
}

/// Słupki animowane przez Core Animation: klatki liczy serwer renderowania, nie aplikacja.
/// Wersja na TimelineView (24 klatki/s) kosztowała ok. 4% CPU przez cały czas grania muzyki.
private struct VisualizerBars: NSViewRepresentable {
    let isAnimating: Bool
    let color: NSColor

    func makeNSView(context: Context) -> VisualizerBarsView { VisualizerBarsView() }

    func updateNSView(_ view: VisualizerBarsView, context: Context) {
        view.setColor(color)
        view.setAnimating(isAnimating)
    }
}

/// Pięć zaokrąglonych słupków jak w Dynamic Island. Każdy ma własną, nieregularną sekwencję
/// wysokości (pętla klatek kluczowych z interpolacją kubiczną), więc ruch jest płynny
/// i nie wygląda na zsynchronizowany.
final class VisualizerBarsView: NSView {
    static let width: CGFloat = 20
    static let height: CGFloat = 14
    private static let barCount = 5
    private static let barWidth: CGFloat = 2.4
    private static let minimumScale: CGFloat = 0.22
    /// Względne wysokości klatek kluczowych dla każdego słupka (pierwsza = ostatnia, żeby pętla była ciągła).
    private static let patterns: [[CGFloat]] = [
        [0.35, 0.8, 0.45, 1.0, 0.3, 0.65, 0.35],
        [0.6, 0.3, 0.95, 0.5, 0.85, 0.25, 0.6],
        [0.9, 0.5, 0.7, 0.3, 1.0, 0.55, 0.9],
        [0.4, 1.0, 0.35, 0.75, 0.45, 0.9, 0.4],
        [0.7, 0.35, 0.85, 0.55, 0.3, 0.8, 0.7]
    ]
    private static let durations: [CFTimeInterval] = [1.9, 2.3, 1.7, 2.1, 2.5]

    private let bars: [CALayer] = (0..<barCount).map { _ in CALayer() }
    private(set) var isAnimating = false
    private var spaceObserver: NSObjectProtocol?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for bar in bars {
            bar.backgroundColor = NSColor.white.cgColor
            bar.cornerRadius = Self.barWidth / 2
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            bar.transform = Self.resting
            bar.opacity = 0
            layer?.addSublayer(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: Self.width, height: Self.height) }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let count = CGFloat(bars.count)
        let spacing = (bounds.width - Self.barWidth * count) / (count - 1)
        for (index, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: Self.height)
            bar.position = CGPoint(x: Self.barWidth / 2 + CGFloat(index) * (Self.barWidth + spacing), y: bounds.midY)
        }
        CATransaction.commit()
    }

    func setColor(_ color: NSColor) {
        let cgColor = color.cgColor
        guard bars.first?.backgroundColor != cgColor else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.4)
        bars.forEach { $0.backgroundColor = cgColor }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NSWorkspace.shared.notificationCenter
        if window == nil {
            if let spaceObserver { center.removeObserver(spaceObserver) }
            spaceObserver = nil
        } else if spaceObserver == nil {
            spaceObserver = center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.restoreWaveIfNeeded() }
            }
        }
        restoreWaveIfNeeded()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        restoreWaveIfNeeded()
    }

    /// System potrafi zdjąć nieskończone animacje warstw (np. przy zmianie biurka);
    /// wtedy słupki stałyby nieruchomo jako kropki. Dodajemy je z powrotem.
    func restoreWaveIfNeeded() {
        guard isAnimating, bars.contains(where: { $0.animation(forKey: "wave") == nil }) else { return }
        isAnimating = false
        setAnimating(true)
    }

    func setAnimating(_ animating: Bool) {
        guard animating != isAnimating else { return }
        isAnimating = animating
        for (index, bar) in bars.enumerated() {
            // Na pauzie słupki znikają (wcześniej zostawało 5 kropek przy notchu).
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = bar.presentation()?.opacity ?? bar.opacity
            fade.toValue = animating ? 1 : 0
            fade.duration = animating ? 0.25 : 0.35
            bar.opacity = animating ? 1 : 0
            bar.add(fade, forKey: "fade")
            if animating {
                bar.removeAnimation(forKey: "settle")
                let pattern = Self.patterns[index]
                let wave = CAKeyframeAnimation(keyPath: "transform.scale.y")
                wave.values = pattern.map { max(Self.minimumScale, $0) }
                wave.calculationMode = .cubic
                wave.duration = Self.durations[index]
                wave.repeatCount = .infinity
                // Wejście z pozycji spoczynkowej zamiast skoku do pierwszej klatki.
                wave.beginTime = CACurrentMediaTime() + 0.05 * Double(index)
                wave.fillMode = .backwards
                bar.add(wave, forKey: "wave")
            } else {
                // Płynne opadnięcie do spoczynku z bieżącej wysokości.
                let current = bar.presentation()?.value(forKeyPath: "transform.scale.y") as? CGFloat ?? Self.minimumScale
                bar.removeAnimation(forKey: "wave")
                let settle = CABasicAnimation(keyPath: "transform.scale.y")
                settle.fromValue = current
                settle.toValue = Self.minimumScale
                settle.duration = 0.35
                settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
                bar.add(settle, forKey: "settle")
            }
        }
    }

    private static var resting: CATransform3D {
        CATransform3DMakeScale(1, minimumScale, 1)
    }
}

/// Kolor akcentu z okładki: średni kolor, rozjaśniony i nasycony, żeby był czytelny na czarnym.
enum ArtworkTint {
    static func color(for artwork: NowPlayingArtwork?) -> Color? {
        guard case .data(let data) = artwork, let image = NSImage(data: data),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return average(of: cgImage).map(Color.init(nsColor:))
    }

    static func average(of image: CGImage) -> NSColor? {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let color = NSColor(
            srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255, alpha: 1
        )
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        // Prawie szara okładka: biały, jak systemowy wizualizer.
        guard saturation > 0.12 else { return .white }
        return NSColor(hue: hue, saturation: min(1, max(saturation, 0.45)), brightness: max(brightness, 0.85), alpha: 1)
    }
}

/// Rozwinięty odtwarzacz w układzie Dynamic Island: okładka, tytuł i wizualizer,
/// pasek postępu z czasem, duże przyciski.
@MainActor
struct MusicExpandedView: View {
    let module: MusicModule

    var body: some View {
        if let track = module.track {
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    MusicArtwork(artwork: track.artwork, size: 42).equatable()
                    VStack(alignment: .leading, spacing: 2) {
                        MusicMarquee(text: track.title)
                            .font(.system(size: 14, weight: .semibold))
                        MusicMarquee(text: track.artist)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    MusicVisualizer(isPlaying: module.isPlaying, tint: module.tint)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 4)
                }
                .frame(height: 42)

                MusicProgress(track: track, isPlaying: module.isPlaying) { module.seek(to: $0) }
                    .id(MusicTrackIdentity(track))

                HStack(spacing: 22) {
                    Button(action: module.previous) {
                        Image(systemName: "backward.fill").font(.system(size: 16))
                    }
                    .buttonStyle(.island(size: 34))
                    .accessibilityLabel("Poprzedni utwór")

                    Button(action: module.togglePlayPause) {
                        Image(systemName: module.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22))
                            .contentTransition(.symbolEffect(.replace.downUp))
                    }
                    .buttonStyle(.island(size: 40))
                    .accessibilityLabel(module.isPlaying ? "Wstrzymaj" : "Odtwórz")

                    Button(action: module.next) {
                        Image(systemName: "forward.fill").font(.system(size: 16))
                    }
                    .buttonStyle(.island(size: 34))
                    .accessibilityLabel("Następny utwór")
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            Text("Nic nie gra").foregroundStyle(.white.opacity(0.55))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Pasek postępu jak w Dynamic Island: czas, cienka kapsuła, czas do końca z minusem.
/// Przeciągnięcie przewija utwór; pasek grubieje pod kursorem.
@MainActor
private struct MusicProgress: View {
    let track: NowPlayingTrack
    let isPlaying: Bool
    let seek: @MainActor (TimeInterval) -> Void

    @State private var draftFraction: Double?
    @State private var isHovered = false

    private var duration: TimeInterval { track.duration.isFinite ? max(0, track.duration) : 0 }
    private var position: TimeInterval {
        let reported = track.position.isFinite ? track.position : 0
        return min(max(draftFraction.map { $0 * duration } ?? reported, 0), duration)
    }
    private var fraction: Double { duration > 0 ? position / duration : 0 }

    var body: some View {
        HStack(spacing: 10) {
            Text(timeString(position))
                .frame(width: 34, alignment: .leading)
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Capsule().fill(.white.opacity(draftFraction == nil && !isHovered ? 0.85 : 1))
                        .frame(width: width * fraction)
                }
                .frame(height: isHovered || draftFraction != nil ? 6 : 4)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { draftFraction = min(max($0.location.x / max(width, 1), 0), 1) }
                        .onEnded { value in
                            let target = min(max(value.location.x / max(width, 1), 0), 1) * duration
                            seek(target)
                            draftFraction = nil
                        }
                )
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isHovered)
                .animation(.linear(duration: draftFraction == nil && isPlaying ? 1 : 0), value: fraction)
                .onHover { isHovered = $0 }
            }
            .frame(height: 12)
            .disabled(duration == 0)
            Text("−" + timeString(max(0, duration - position)))
                .frame(width: 38, alignment: .trailing)
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .foregroundStyle(.white.opacity(0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pozycja odtwarzania")
        .accessibilityValue("\(timeString(position)) z \(timeString(duration))")
    }

    private func timeString(_ seconds: TimeInterval) -> String {
        Duration.seconds(min(seconds, 999_999_999)).formatted(.time(pattern: .minuteSecond))
    }
}

@MainActor
private struct MusicMarquee: View {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var availableWidth: CGFloat = 0
    @State private var start = Date.now

    private let gap: CGFloat = 24
    private var scrolls: Bool { !reduceMotion && textWidth > availableWidth && availableWidth > 0 }

    var body: some View {
        Text(text)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
            .opacity(scrolls ? 0 : 1)
            .overlay(alignment: .leading) {
                Text(text)
                    .lineLimit(1)
                    .fixedSize()
                    .hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
            }
            .overlay(alignment: .leading) {
                if scrolls {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                        let distance = textWidth + gap
                        let cycle = 1.2 + distance / 26
                        let phase = max(0, context.date.timeIntervalSince(start)).truncatingRemainder(dividingBy: cycle)
                        HStack(spacing: gap) {
                            Text(text)
                            Text(text)
                        }
                        .lineLimit(1)
                        .fixedSize()
                        .offset(x: -max(0, phase - 1.2) * 26)
                    }
                    .accessibilityHidden(true)
                }
            }
            .clipped()
            .accessibilityLabel(text)
            .onChange(of: text) { _, _ in start = .now }
            .onChange(of: scrolls) { _, _ in start = .now }
    }
}
