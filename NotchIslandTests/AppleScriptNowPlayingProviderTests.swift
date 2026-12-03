import Foundation
import Testing
@testable import NotchIsland

@MainActor
struct AppleScriptNowPlayingProviderTests {
    @Test func prefersPlayingSpotifyAndConvertsMilliseconds() async throws {
        let executor = StubScriptExecutor(results: [
            .spotify: .init(title: "Zażółć 🎵", artist: "A", album: "B", duration: 123_500,
                            position: 15.25, state: "playing", artworkURL: "https://example.com/cover.jpg"),
            .music: .init(title: "Music", artist: "C", album: "D", duration: 60,
                          position: 1, state: "paused")
        ])
        let provider = AppleScriptNowPlayingProvider(executor: executor)
        let candidate = await provider.readCurrentTrack()
        let track = try #require(candidate)

        #expect(track.source == .spotify)
        #expect(track.title == "Zażółć 🎵")
        #expect(track.artist == "A")
        #expect(track.album == "B")
        #expect(track.duration == 123.5)
        #expect(track.position == 15.25)
        #expect(track.state == .playing)
        let artworkURL = try #require(URL(string: "https://example.com/cover.jpg"))
        #expect(track.artwork == .url(artworkURL))
    }

    @Test func parsesMusicArtworkAndClampsPosition() async throws {
        let image = Data([0xff, 0xd8, 0xff, 0xd9])
        let executor = StubScriptExecutor(results: [
            .music: .init(title: "Music", artist: "", album: "", duration: 60,
                          position: 61, state: "paused", artworkData: image)
        ])
        let candidate = await AppleScriptNowPlayingProvider(executor: executor).readCurrentTrack()
        let track = try #require(candidate)
        #expect(track.artwork == .data(image))
        #expect(track.duration == 60)
        #expect(track.position == 60)
        #expect(track.state == .paused)
    }

    @Test func rejectsInvalidMetadata() async {
        let executor = StubScriptExecutor(results: [
            .spotify: .init(title: "Broken", artist: "", album: "", duration: .infinity,
                            position: 10, state: "playing"),
            .music: .init(title: "", artist: "", album: "", duration: 12,
                          position: 10, state: "paused")
        ])
        let track = await AppleScriptNowPlayingProvider(executor: executor).readCurrentTrack()
        #expect(track == nil)
    }

    @Test func stoppedApplicationIsNotScripted() async {
        let provider = AppleScriptNowPlayingProvider(
            executor: SystemAppleScriptExecutor(runningProcess: { _ in nil })
        )
        let track = await provider.readCurrentTrack()
        #expect(track == nil)
    }

    @Test func handlesPlayerThatExitsBeforeAppleEventIsSent() async {
        let executor = SystemAppleScriptExecutor(runningProcess: { _ in
            RunningPlayer(pid: .max, bundleURL: URL(fileURLWithPath: "/System/Applications/Music.app"))
        })

        let track = await executor.read(from: .music)
        #expect(track == nil)
    }
}

private struct StubScriptExecutor: AppleScriptExecuting {
    let results: [NowPlayingSource: AppleScriptTrack]

    func read(from source: NowPlayingSource) async -> AppleScriptTrack? { results[source] }
    func send(_ command: NowPlayingCommand, to source: NowPlayingSource) async {}
}
