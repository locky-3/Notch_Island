import Foundation
import Testing
@testable import NotchIsland

@MainActor
@Suite("MediaRemoteAdapterProvider")
struct MediaRemoteAdapterProviderTests {
    private func makeProvider(_ launcher: FakeAdapterLauncher?) -> MediaRemoteAdapterProvider {
        MediaRemoteAdapterProvider(
            launcher: launcher,
            initialBackoff: .milliseconds(10),
            maxBackoff: .milliseconds(40),
            healthyRuntime: .seconds(30)
        )
    }

    @Test func publishesTrackAndReportsFirstData() async throws {
        let launcher = FakeAdapterLauncher()
        let provider = makeProvider(launcher)
        var events: [MediaRemoteAdapterEvent] = []
        provider.onEvent = { events.append($0) }
        provider.start()

        let session = try #require(launcher.sessions.first)
        session.send(AdapterFixtures.spotifyPaused)
        #expect(await eventually { provider.currentTrack?.title == "Utwór" })
        session.send(AdapterFixtures.nothingPlaying)
        #expect(await eventually { provider.currentTrack == nil })
        #expect(events == [.receivedData])
        provider.stop()
    }

    @Test func restartsAfterCrashWithGrowingBackoff() async {
        let launcher = FakeAdapterLauncher()
        let provider = makeProvider(launcher)
        var crashes: [Int] = []
        provider.onEvent = { if case .crashed(let count, _) = $0 { crashes.append(count) } }
        provider.start()

        launcher.sessions[0].crash()
        #expect(await eventually { launcher.sessions.count == 2 })
        launcher.sessions[1].crash()
        #expect(await eventually { launcher.sessions.count == 3 })
        #expect(crashes == [1, 2])

        #expect(provider.backoff(forAttempt: 1) == .milliseconds(10))
        #expect(provider.backoff(forAttempt: 2) == .milliseconds(20))
        #expect(provider.backoff(forAttempt: 3) == .milliseconds(40))
        #expect(provider.backoff(forAttempt: 10) == .milliseconds(40))
        provider.stop()
    }

    @Test func stopTerminatesProcessAndDoesNotRestart() async throws {
        let launcher = FakeAdapterLauncher()
        let provider = makeProvider(launcher)
        provider.start()
        let session = try #require(launcher.sessions.first)

        provider.stop()
        #expect(session.wasTerminated)
        try await Task.sleep(for: .milliseconds(80))
        #expect(launcher.sessions.count == 1)
        #expect(!provider.isRunning)
    }

    @Test func missingAdapterIsReportedAsUnavailable() {
        let provider = makeProvider(nil)
        var events: [MediaRemoteAdapterEvent] = []
        provider.onEvent = { events.append($0) }
        provider.start()
        #expect(events.count == 1)
        if case .unavailable = events.first {} else { Issue.record("oczekiwano .unavailable, jest \(events)") }
    }

    @Test func sendsControlCommands() async throws {
        let launcher = FakeAdapterLauncher()
        let provider = makeProvider(launcher)
        provider.start()
        launcher.sessions[0].send(AdapterFixtures.spotifyPaused)
        #expect(await eventually { provider.currentTrack != nil })

        await provider.playPause()
        await provider.next()
        await provider.previous()
        await provider.seek(to: 12.5)
        await provider.seek(to: 999)   // przycięte do długości utworu (200 s)
        #expect(launcher.commands == [
            ["send", "2"], ["send", "4"], ["send", "5"],
            ["seek", "12500000"], ["seek", "200000000"],
        ])
        provider.stop()
    }
}
