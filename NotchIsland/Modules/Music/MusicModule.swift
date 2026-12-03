import SwiftUI

@MainActor
@Observable
final class MusicModule: IslandModule {
    let id = "music"
    let name = "Muzyka"
    let systemImage = "music.note"
    /// AppleScript (zapas, gdy MediaRemote nie działa). Moduł działa bez tej zgody, więc jest
    /// włączony od początku; system zapyta przy pierwszym sterowaniu Spotify albo Muzyką.
    let permissions: [AppPermission] = [.automation]
    let isEnabledByDefault = true

    static let soundKey = "sound"
    /// Dłuższe niż to „utwory” to muzyka; krótsze to dźwięki powiadomień z przeglądarki
    /// (np. Messenger), które macOS też zgłasza jako odtwarzanie.
    static let notificationSoundLimit: TimeInterval = 10

    let provider: any NowPlayingProvider
    /// Ostatni prawdziwy utwór (bez dźwięków powiadomień).
    private(set) var track: NowPlayingTrack?
    /// Dźwięk powiadomienia pokazywany przez chwilę zamiast odtwarzacza.
    private(set) var sound: NowPlayingTrack?

    /// Stan po kliknięciu, zanim odtwarzacz go potwierdzi (adapter odpowiada po ok. 0,3 s).
    /// Dzięki temu przycisk reaguje od razu.
    private(set) var pendingState: PlaybackState?
    /// Akcent z okładki: kolor wizualizera, jak w Dynamic Island.
    private(set) var tint: Color = .white

    var isPlaying: Bool { (pendingState ?? track?.state) == .playing }

    @ObservationIgnored private var pendingTask: Task<Void, Never>?
    @ObservationIgnored private var soundTask: Task<Void, Never>?

    @ObservationIgnored private let activities = ActivityChannel(moduleID: "music")
    @ObservationIgnored private var observationID: UUID?
    @ObservationIgnored private var lastTrack: MusicTrackIdentity?
    @ObservationIgnored private var wasPlaying = false

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    init(provider: any NowPlayingProvider = FallbackNowPlayingProvider()) {
        self.provider = provider
    }

    func start() {
        guard observationID == nil else { return }
        let id = UUID()
        observationID = id
        provider.start()
        observeTrack(id: id)
    }

    func stop() {
        guard observationID != nil else { return }
        observationID = nil
        lastTrack = nil
        wasPlaying = false
        pendingTask?.cancel()
        pendingState = nil
        soundTask?.cancel()
        sound = nil
        track = nil
        provider.stop()
        activities.endAll()
    }

    private func observeTrack(id: UUID) {
        guard observationID == id else { return }
        let track = withObservationTracking {
            provider.currentTrack
        } onChange: { [weak self] in
            // Observation fires before the provider writes the new value.
            Task { @MainActor in self?.observeTrack(id: id) }
        }

        if let track, Self.isNotificationSound(track) {
            showSound(track)
            return
        }
        self.track = track
        if let pendingState, track?.state == pendingState { self.pendingState = nil }

        let identity = track.map(MusicTrackIdentity.init)
        if identity != lastTrack {
            tint = track.flatMap { ArtworkTint.color(for: $0.artwork) } ?? .white
            if identity == nil {
                activities.end("trackChanged")
            } else {
                activities.show("trackChanged", priority: .medium, lifetime: .timed(.seconds(2)))
            }
            lastTrack = identity
        }

        let playing = track?.state == .playing
        guard playing != wasPlaying else { return }
        wasPlaying = playing
        if playing {
            activities.show("playing", priority: .medium, lifetime: .continuous)
        } else {
            activities.end("playing")
        }
    }

    static func isNotificationSound(_ track: NowPlayingTrack) -> Bool {
        track.duration > 0 && track.duration < notificationSoundLimit
    }

    /// Krótka pigułka powiadomienia; odtwarzacz i jego aktywność zostają bez zmian.
    private func showSound(_ newSound: NowPlayingTrack) {
        guard sound.map(MusicTrackIdentity.init) != MusicTrackIdentity(newSound) else { return }
        sound = newSound
        activities.show(Self.soundKey, priority: .medium, lifetime: .timed(.seconds(2.5)))
        soundTask?.cancel()
        soundTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            self?.sound = nil
        }
    }

    /// Tytuł karty bez licznika nieprzeczytanych, np. „(6) Messenger” → „Messenger”.
    static func displayTitle(_ title: String) -> String {
        title.replacing(/^\(\d+\)\s*/, with: "")
    }

    // MARK: Sterowanie

    func togglePlayPause() {
        pendingState = isPlaying ? .paused : .playing
        pendingTask?.cancel()
        pendingTask = Task { [weak self, provider] in
            await provider.playPause()
            // Odtwarzacz nie potwierdził w 2 s: wracamy do tego, co zgłasza.
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.pendingState = nil
        }
    }

    func next() { Task { [provider] in await provider.next() } }
    func previous() { Task { [provider] in await provider.previous() } }
    func seek(to position: TimeInterval) { Task { [provider] in await provider.seek(to: position) } }

    // MARK: Widoki

    func compactWidth(for activity: Activity) -> CGFloat {
        activity.key == Self.soundKey ? 110 : IslandMetrics.compactSideWidth
    }

    var expandedSize: CGSize {
        sound == nil
            ? CGSize(width: IslandMetrics.expandedMinWidth, height: IslandMetrics.expandedContentHeight)
            : CGSize(width: 320, height: 66)
    }

    func compactLeading(for activity: Activity) -> some View {
        let shown = activity.key == Self.soundKey ? sound : track
        return MusicArtwork(artwork: shown?.artwork, size: 22)
            .equatable()
            .id(shown.map(MusicTrackIdentity.init))
            .padding(.leading, 6)
    }

    @ViewBuilder
    func compactTrailing(for activity: Activity) -> some View {
        if activity.key == Self.soundKey, let sound {
            Text(Self.displayTitle(sound.title))
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .padding(.trailing, 8)
        } else {
            MusicVisualizer(isPlaying: isPlaying, tint: tint)
                .padding(.trailing, 8)
        }
    }

    @ViewBuilder
    func expandedView() -> some View {
        if let sound {
            HStack(spacing: 12) {
                MusicArtwork(artwork: sound.artwork, size: 40).equatable()
                Text(Self.displayTitle(sound.title))
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
        } else {
            MusicExpandedView(module: self)
        }
    }
}

struct MusicTrackIdentity: Hashable {
    let application: String
    let title: String
    let artist: String
    let album: String

    init(_ track: NowPlayingTrack) {
        application = track.bundleIdentifier
        title = track.title
        artist = track.artist
        album = track.album
    }
}
