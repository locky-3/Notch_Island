import SwiftUI

@MainActor
private func previewMusicModule(state: PlaybackState = .playing) -> MusicModule {
    let track = NowPlayingTrack(
        bundleIdentifier: NowPlayingSource.spotify.rawValue,
        title: "Długi tytuł utworu do sprawdzenia przewijania tekstu w widoku muzyki",
        artist: "Artysta", album: "Album", duration: 235, position: 72,
        state: state, artwork: nil
    )
    return MusicModule(provider: MockNowPlayingProvider(currentTrack: track))
}

private let playbackActivity = Activity(
    moduleID: "music", key: "playing", priority: .medium, lifetime: .continuous
)

#Preview("Okładka compact") {
    previewMusicModule().compactLeading(for: playbackActivity)
        .padding()
        .preferredColorScheme(.dark)
}

#Preview("Wizualizer compact") {
    VStack {
        previewMusicModule().compactTrailing(for: playbackActivity)
        previewMusicModule(state: .paused).compactTrailing(for: playbackActivity)
    }
    .padding()
    .preferredColorScheme(.dark)
}

#Preview("Odtwarzacz expanded") {
    previewMusicModule().expandedView()
        .padding()
        .frame(width: 420)
        .preferredColorScheme(.dark)
}
