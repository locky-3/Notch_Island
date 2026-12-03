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
        .clipShape(.rect(cornerRadius: size == 20 ? 5 : 10))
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VisualizerBars(isAnimating: isPlaying && !reduceMotion)
            .frame(width: VisualizerBarsView.width, height: VisualizerBarsView.height)
            .accessibilityHidden(true)
    }
}

/// Słupki animowane przez Core Animation: klatki liczy serwer renderowania, nie aplikacja.
/// Wersja na TimelineView (24 klatki/s) kosztowała ok. 4% CPU przez cały czas grania muzyki.
private struct VisualizerBars: NSViewRepresentable {
    let isAnimating: Bool

    func makeNSView(context: Context) -> VisualizerBarsView { VisualizerBarsView() }

    func updateNSView(_ view: VisualizerBarsView, context: Context) {
        view.setAnimating(isAnimating)
    }
}

final class VisualizerBarsView: NSView {
    static let width: CGFloat = 14
    static let height: CGFloat = 14
    private static let barWidth: CGFloat = 2
    private static let restingHeight: CGFloat = 4
    /// Różne okresy słupków, żeby ruch nie wyglądał na zsynchronizowany.
    private static let durations: [CFTimeInterval] = [0.42, 0.55, 0.37, 0.61]

    private let bars: [CALayer] = durations.map { _ in CALayer() }
    private(set) var isAnimating = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for bar in bars {
            bar.backgroundColor = NSColor.white.cgColor
            bar.cornerRadius = Self.barWidth / 2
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
        let spacing = (bounds.width - Self.barWidth * CGFloat(bars.count)) / CGFloat(bars.count - 1)
        for (index, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: Self.height)
            bar.position = CGPoint(x: Self.barWidth / 2 + CGFloat(index) * (Self.barWidth + spacing), y: bounds.midY)
            if !isAnimating { bar.transform = Self.resting }
        }
        CATransaction.commit()
    }

    func setAnimating(_ animating: Bool) {
        guard animating != isAnimating else { return }
        isAnimating = animating
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.removeAllAnimations()
            bar.transform = Self.resting
            guard animating else { continue }
            let animation = CABasicAnimation(keyPath: "transform.scale.y")
            animation.fromValue = Self.restingHeight / Self.height
            animation.toValue = 1
            animation.duration = Self.durations[index]
            animation.autoreverses = true
            animation.repeatCount = .infinity
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.timeOffset = Self.durations[index] * Double(index) / 2
            bar.add(animation, forKey: "level")
        }
        CATransaction.commit()
    }

    private static var resting: CATransform3D {
        CATransform3DMakeScale(1, restingHeight / height, 1)
    }
}

@MainActor
struct MusicExpandedView: View {
    let provider: any NowPlayingProvider

    var body: some View {
        if let track = provider.currentTrack {
            VStack(spacing: 5) {
                HStack(spacing: 12) {
                    MusicArtwork(artwork: track.artwork, size: 64).equatable()
                    VStack(alignment: .leading, spacing: 4) {
                        MusicMarquee(text: track.title).font(.headline)
                        MusicMarquee(text: track.artist).font(.subheadline).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        control("Poprzedni utwór", symbol: "backward.fill") { await provider.previous() }
                        control(
                            track.state == .playing ? "Wstrzymaj" : "Odtwórz",
                            symbol: track.state == .playing ? "pause.fill" : "play.fill"
                        ) { await provider.playPause() }
                        control("Następny utwór", symbol: "forward.fill") { await provider.next() }
                    }
                    .buttonStyle(.borderless)
                }
                MusicProgress(track: track) { position in
                    guard provider.currentTrack.map(MusicTrackIdentity.init) == MusicTrackIdentity(track) else { return }
                    await provider.seek(to: position)
                }
                .id(MusicTrackIdentity(track))
            }
        } else {
            Text("Brak odtwarzania").foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func control(
        _ title: String,
        symbol: String,
        action: @escaping @MainActor () async -> Void
    ) -> some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: symbol).frame(width: 24, height: 24)
        }
        .accessibilityLabel(title)
        .help(title)
    }
}

@MainActor
private struct MusicProgress: View {
    let track: NowPlayingTrack
    let seek: @MainActor (TimeInterval) async -> Void

    @State private var scrubbing = false
    @State private var draftPosition: TimeInterval?

    private var duration: TimeInterval { track.duration.isFinite ? max(0, track.duration) : 0 }
    private var position: TimeInterval {
        min(max(draftPosition ?? (track.position.isFinite ? track.position : 0), 0), duration)
    }

    var body: some View {
        VStack(spacing: 0) {
            Slider(
                value: Binding(get: { position }, set: { value in
                    if scrubbing { draftPosition = value } else { Task { await seek(value) } }
                }),
                in: 0...max(duration, 1)
            ) { Text("Pozycja odtwarzania") } onEditingChanged: { editing in
                scrubbing = editing
                if editing {
                    draftPosition = position
                } else if let draftPosition {
                    Task { await seek(draftPosition) }
                    self.draftPosition = nil
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .disabled(duration == 0)
            HStack {
                Text(timeString(position))
                Spacer()
                Text(timeString(duration))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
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
