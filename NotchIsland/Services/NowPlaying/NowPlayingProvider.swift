import Foundation
import Observation

enum NowPlayingSource: String, CaseIterable, Sendable {
    case spotify = "com.spotify.client"
    case music = "com.apple.Music"
}

enum PlaybackState: String, Sendable {
    case playing
    case paused
    case stopped
    case fastForwarding = "fast forwarding"
    case rewinding
}

enum NowPlayingArtwork: Equatable, Sendable {
    case url(URL)
    case data(Data)
}

struct NowPlayingTrack: Equatable, Sendable {
    let source: NowPlayingSource
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let position: TimeInterval
    let state: PlaybackState
    let artwork: NowPlayingArtwork?
}

@MainActor
protocol NowPlayingProvider: AnyObject, Observable {
    var currentTrack: NowPlayingTrack? { get }
    func start()
    func stop()
    func playPause() async
    func next() async
    func previous() async
    func seek(to position: TimeInterval) async
}

@MainActor
@Observable
final class MockNowPlayingProvider: NowPlayingProvider {
    var currentTrack: NowPlayingTrack?

    init(currentTrack: NowPlayingTrack? = nil) {
        self.currentTrack = currentTrack
    }

    func start() {}
    func stop() {}
    func playPause() async {}
    func next() async {}
    func previous() async {}
    func seek(to position: TimeInterval) async {}
}
