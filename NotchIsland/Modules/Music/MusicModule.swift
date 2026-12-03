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

    let provider: any NowPlayingProvider
    var track: NowPlayingTrack? { provider.currentTrack }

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

        let identity = track.map(MusicTrackIdentity.init)
        if identity != lastTrack {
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

    func compactLeading(for activity: Activity) -> some View {
        MusicArtwork(artwork: track?.artwork, size: 20)
            .equatable()
            .id(track.map(MusicTrackIdentity.init))
    }

    func compactTrailing(for activity: Activity) -> some View {
        MusicVisualizer(isPlaying: track?.state == .playing)
    }

    func expandedView() -> some View {
        MusicExpandedView(provider: provider)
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
