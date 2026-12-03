import Foundation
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

@MainActor
@Suite("Dźwięki powiadomień")
struct NotificationSoundTests {
    private func item(_ title: String, duration: TimeInterval, state: PlaybackState = .playing) -> NowPlayingTrack {
        NowPlayingTrack(bundleIdentifier: "com.apple.Safari", title: title, artist: "", album: "",
                        duration: duration, position: 0, state: state, artwork: nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func shortSoundShowsBriefPillAndKeepsMusic() async {
        let song = item("Going to Babble On", duration: 240)
        let provider = MockNowPlayingProvider(currentTrack: song)
        let module = MusicModule(provider: provider)
        var updates = module.activityUpdates.makeAsyncIterator()
        module.start()
        _ = await updates.next()   // trackChanged
        _ = await updates.next()   // playing

        provider.currentTrack = item("(6) Messenger | Facebook", duration: 1)
        guard case .show(let alert)? = await updates.next() else { Issue.record("brak powiadomienia"); return }
        #expect(alert.key == MusicModule.soundKey)
        #expect(alert.lifetime == .timed(.seconds(2.5)))
        #expect(module.track == song)   // odtwarzacz zostaje przy utworze
        #expect(module.sound?.title == "(6) Messenger | Facebook")
        #expect(module.expandedSize.height < IslandMetrics.expandedContentHeight)
        #expect(module.compactWidth(for: alert) > IslandMetrics.compactSideWidth)
        module.stop()
    }

    @Test func classifiesAndCleansTitles() {
        #expect(MusicModule.isNotificationSound(item("ping", duration: 1)))
        #expect(!MusicModule.isNotificationSound(item("live", duration: 0)))   // stream bez długości
        #expect(!MusicModule.isNotificationSound(item("song", duration: 180)))
        #expect(MusicModule.displayTitle("(6) Messenger | Facebook") == "Messenger | Facebook")
        #expect(MusicModule.displayTitle("Messenger") == "Messenger")
    }
}
