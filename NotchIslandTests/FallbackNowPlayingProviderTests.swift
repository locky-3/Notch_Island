import Foundation
import Testing
@testable import NotchIsland

@MainActor
@Suite("FallbackNowPlayingProvider")
struct FallbackNowPlayingProviderTests {
    private struct Setup {
        let launcher: FakeAdapterLauncher
        let appleScript: SpyNowPlayingProvider
        let provider: FallbackNowPlayingProvider
    }

    private func makeSetup(
        mode: NowPlayingSourceMode = .auto,
        launcherAvailable: Bool = true,
        timeout: Duration = .milliseconds(100)
    ) -> Setup {
        let launcher = FakeAdapterLauncher()
        let adapter = MediaRemoteAdapterProvider(
            launcher: launcherAvailable ? launcher : nil,
            initialBackoff: .milliseconds(5),
            maxBackoff: .milliseconds(10)
        )
        let appleScript = SpyNowPlayingProvider()
        let provider = FallbackNowPlayingProvider(
            adapter: adapter,
            appleScript: appleScript,
            mode: { mode },
            firstDataTimeout: timeout,
            maxCrashes: 3
        )
        return Setup(launcher: launcher, appleScript: appleScript, provider: provider)
    }

    @Test func usesAdapterWhileItDeliversData() async throws {
        let setup = makeSetup()
        setup.provider.start()
        setup.launcher.sessions[0].send(AdapterFixtures.spotifyPaused)

        #expect(await eventually { setup.provider.currentTrack?.title == "Utwór" })
        try await Task.sleep(for: .milliseconds(200))   // dłużej niż timeout
        #expect(setup.provider.active == .adapter)
        #expect(setup.appleScript.startCount == 0)
        setup.provider.stop()
    }

    @Test func fallsBackWhenAdapterIsSilent() async {
        let setup = makeSetup()
        setup.provider.start()

        #expect(await eventually { setup.provider.active == .appleScript })
        #expect(setup.appleScript.startCount == 1)
        #expect(setup.launcher.sessions[0].wasTerminated)
        #expect(setup.provider.fallbackReason?.contains("nie przysłał danych") == true)
        setup.provider.stop()
    }

    @Test func fallsBackAfterThreeCrashes() async {
        let setup = makeSetup(timeout: .seconds(10))
        setup.provider.start()

        for attempt in 0..<3 {
            #expect(await eventually { setup.launcher.sessions.count == attempt + 1 })
            if attempt < 2 { #expect(setup.provider.active == .adapter) }
            setup.launcher.sessions[attempt].crash()
        }
        #expect(await eventually { setup.provider.active == .appleScript })
        #expect(setup.provider.fallbackReason?.contains("3 awarie") == true)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(setup.launcher.sessions.count == 3)   // brak kolejnych restartów
        setup.provider.stop()
    }

    @Test func fallsBackImmediatelyWithoutBundledAdapter() {
        let setup = makeSetup(launcherAvailable: false, timeout: .seconds(10))
        setup.provider.start()
        #expect(setup.provider.active == .appleScript)
        #expect(setup.appleScript.startCount == 1)
    }

    @Test func appleScriptOnlyModeSkipsAdapter() async {
        let setup = makeSetup(mode: .appleScriptOnly)
        setup.provider.start()
        #expect(setup.provider.active == .appleScript)
        #expect(setup.launcher.sessions.isEmpty)
        #expect(setup.provider.fallbackReason == nil)

        await setup.provider.playPause()
        #expect(setup.appleScript.playPauseCount == 1)
        setup.provider.stop()
        #expect(setup.appleScript.stopCount >= 1)
        #expect(setup.provider.active == nil)
    }

    @Test func modeIsReadFromDefaults() throws {
        let defaults = try #require(UserDefaults(suiteName: "NotchIslandTests.\(UUID().uuidString)"))
        #expect(NowPlayingSourceMode.current(in: defaults) == .auto)
        defaults.set(NowPlayingSourceMode.appleScriptOnly.rawValue, forKey: NowPlayingSourceMode.defaultsKey)
        #expect(NowPlayingSourceMode.current(in: defaults) == .appleScriptOnly)
        defaults.set("nonsense", forKey: NowPlayingSourceMode.defaultsKey)
        #expect(NowPlayingSourceMode.current(in: defaults) == .auto)
    }
}
