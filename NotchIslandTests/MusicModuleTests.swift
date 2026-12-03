import Testing
@testable import NotchIsland

@MainActor
struct MusicModuleTests {
    @Test func showsTrackChangeForTwoSecondsAndUpdatesPlayingActivity() async {
        let provider = MockNowPlayingProvider(currentTrack: track("Pierwszy", .playing))
        let module = MusicModule(provider: provider)
        var updates = module.activityUpdates.makeAsyncIterator()
        module.start()
        defer { module.stop() }

        #expect(await updates.next() == .show(Activity(
            moduleID: "music", key: "trackChanged", priority: .medium, lifetime: .timed(.seconds(2))
        )))
        #expect(await updates.next() == .show(Activity(
            moduleID: "music", key: "playing", priority: .medium, lifetime: .continuous
        )))

        provider.currentTrack = track("Pierwszy", .paused, position: 15)
        #expect(await updates.next() == .end(key: "playing"))

        provider.currentTrack = track("Drugi", .playing)
        #expect(await updates.next() == .show(Activity(
            moduleID: "music", key: "trackChanged", priority: .medium, lifetime: .timed(.seconds(2))
        )))
        #expect(await updates.next() == .show(Activity(
            moduleID: "music", key: "playing", priority: .medium, lifetime: .continuous
        )))
    }

    private func track(_ title: String, _ state: PlaybackState, position: Double = 0) -> NowPlayingTrack {
        NowPlayingTrack(bundleIdentifier: NowPlayingSource.spotify.rawValue, title: title,
                        artist: "Artysta", album: "Album", duration: 180, position: position,
                        state: state, artwork: nil)
    }
}
