import CoreGraphics
import Testing
@testable import NotchIsland

@Suite("Klawisze specjalne i kroki")
struct MediaKeyTests {
    @Test func decodesKeyDownUpAndRepeat() throws {
        let down = try #require(MediaKeyPress(data1: (0 << 16) | (0xA << 8), flags: []))
        #expect(down == MediaKeyPress(key: .volumeUp, isDown: true))

        let up = try #require(MediaKeyPress(data1: (7 << 16) | (0xB << 8), flags: []))
        #expect(up == MediaKeyPress(key: .mute, isDown: false))

        let repeated = try #require(MediaKeyPress(data1: (3 << 16) | (0xA << 8) | 1, flags: []))
        #expect(repeated.key == .brightnessDown)
        #expect(repeated.isRepeat)
    }

    @Test func fineStepNeedsShiftAndOption() throws {
        let data1 = MediaKeyPress(key: .volumeDown, isDown: true).data1
        #expect(MediaKeyPress(data1: data1, flags: [.maskShift, .maskAlternate])?.isFineStep == true)
        #expect(MediaKeyPress(data1: data1, flags: [.maskShift])?.isFineStep == false)
        #expect(MediaKeyPress(data1: data1, flags: [.maskAlternate])?.isFineStep == false)
    }

    @Test func ignoresOtherKeysAndStates() {
        #expect(MediaKeyPress(data1: (16 << 16) | (0xA << 8), flags: []) == nil)  // play/pause
        #expect(MediaKeyPress(data1: (0 << 16) | (0x5 << 8), flags: []) == nil)
    }

    @Test(arguments: MediaKey.allCases)
    func data1RoundTrips(key: MediaKey) {
        let press = MediaKeyPress(key: key, isDown: true, isRepeat: true)
        #expect(MediaKeyPress(data1: press.data1, flags: []) == press)
    }

    @Test func stepsBySixteenthsAndSnapsToGrid() {
        #expect(LevelStep.next(from: 0.5, up: true, fine: false) == 0.5625)
        #expect(LevelStep.next(from: 0.5, up: false, fine: false) == 0.4375)
        #expect(LevelStep.next(from: 0.30, up: true, fine: false) == 0.3125)
        #expect(LevelStep.next(from: 0.30, up: false, fine: false) == 0.25)
    }

    @Test func fineStepIsOneSixtyFourth() {
        #expect(LevelStep.next(from: 0.5, up: true, fine: true) == 0.515625)
        #expect(LevelStep.next(from: 0.5, up: false, fine: true) == 0.484375)
    }

    @Test func clampsAtBothEnds() {
        #expect(LevelStep.next(from: 1, up: true, fine: false) == 1)
        #expect(LevelStep.next(from: 0, up: false, fine: false) == 0)
        #expect(LevelStep.next(from: 0.99, up: true, fine: false) == 1)
        #expect(LevelStep.next(from: 0.01, up: false, fine: false) == 0)
    }

    @Test func sixteenPressesCoverFullRange() {
        var level: Float = 0
        for _ in 0..<16 { level = LevelStep.next(from: level, up: true, fine: false) }
        #expect(level == 1)
        for _ in 0..<64 { level = LevelStep.next(from: level, up: false, fine: true) }
        #expect(level == 0)
    }
}

@MainActor
@Suite("MediaKeyHandler")
struct MediaKeyHandlerTests {
    private func makeHandler(
        volume: MockVolumeController = MockVolumeController(),
        brightness: MockBrightnessController = MockBrightnessController()
    ) -> (MediaKeyHandler, EventRecorder) {
        let handler = MediaKeyHandler(volume: volume, brightness: brightness, brightnessReadbackDelay: .milliseconds(10))
        let recorder = EventRecorder()
        handler.onEvent = { recorder.events.append($0) }
        return (handler, recorder)
    }

    @Test func volumeKeysChangeVolumeAndAreConsumed() {
        let volume = MockVolumeController(volume: 0.5)
        let (handler, recorder) = makeHandler(volume: volume)

        #expect(handler.handle(MediaKeyPress(key: .volumeUp, isDown: true)) == .consume)
        #expect(volume.volume == 0.5625)
        #expect(handler.handle(MediaKeyPress(key: .volumeDown, isDown: true, isFineStep: true)) == .consume)
        #expect(volume.volume == 0.546875)
        #expect(recorder.events == [.volume(level: 0.5625, isMuted: false), .volume(level: 0.546875, isMuted: false)])
    }

    @Test func keyUpIsConsumedWithoutChange() {
        let volume = MockVolumeController(volume: 0.5)
        let (handler, recorder) = makeHandler(volume: volume)
        #expect(handler.handle(MediaKeyPress(key: .volumeUp, isDown: false)) == .consume)
        #expect(volume.volume == 0.5)
        #expect(recorder.events.isEmpty)
    }

    @Test func volumeUpUnmutes() {
        let volume = MockVolumeController(volume: 0.25, isMuted: true)
        let (handler, recorder) = makeHandler(volume: volume)
        _ = handler.handle(MediaKeyPress(key: .volumeUp, isDown: true))
        #expect(!volume.isMuted)
        #expect(recorder.events == [.volume(level: 0.3125, isMuted: false)])
    }

    @Test func muteTogglesButNotOnRepeat() {
        let volume = MockVolumeController(volume: 0.5)
        let (handler, recorder) = makeHandler(volume: volume)
        _ = handler.handle(MediaKeyPress(key: .mute, isDown: true))
        #expect(volume.isMuted)
        _ = handler.handle(MediaKeyPress(key: .mute, isDown: true, isRepeat: true))
        #expect(volume.isMuted)
        _ = handler.handle(MediaKeyPress(key: .mute, isDown: true))
        #expect(!volume.isMuted)
        #expect(recorder.events.count == 3)
    }

    @Test func passesVolumeWhenDeviceHasNoVolumeControl() {
        let volume = MockVolumeController(volume: 0.5)
        volume.canSetVolume = false
        volume.canMute = false
        let (handler, recorder) = makeHandler(volume: volume)
        #expect(handler.handle(MediaKeyPress(key: .volumeUp, isDown: true)) == .pass)
        #expect(handler.handle(MediaKeyPress(key: .mute, isDown: true)) == .pass)
        #expect(volume.volume == 0.5)
        #expect(recorder.events.isEmpty)
    }

    @Test func brightnessKeysChangeBrightness() {
        let brightness = MockBrightnessController(brightness: 0.5)
        let (handler, recorder) = makeHandler(brightness: brightness)
        #expect(handler.handle(MediaKeyPress(key: .brightnessDown, isDown: true)) == .consume)
        #expect(brightness.brightness == 0.4375)
        #expect(recorder.events == [.brightness(level: 0.4375)])
    }

    @Test func withoutDisplayServicesBrightnessPassesAndHUDShowsSystemChange() async {
        let brightness = MockBrightnessController(brightness: 0.5)
        brightness.canSetBrightness = false
        let (handler, recorder) = makeHandler(brightness: brightness)

        #expect(handler.handle(MediaKeyPress(key: .brightnessUp, isDown: true)) == .pass)
        brightness.brightness = 0.5625   // system zmienił jasność sam
        #expect(await eventually { recorder.events == [.brightness(level: 0.5625)] })
    }

    @Test func unreadableBrightnessPassesSilently() async throws {
        let brightness = MockBrightnessController(brightness: nil)
        let (handler, recorder) = makeHandler(brightness: brightness)
        #expect(handler.handle(MediaKeyPress(key: .brightnessUp, isDown: true)) == .pass)
        try await Task.sleep(for: .milliseconds(50))
        #expect(recorder.events.isEmpty)
    }
}

@MainActor
final class EventRecorder {
    var events: [HUDEvent] = []
}

@MainActor
final class SpyOnboarding: AccessibilityOnboardingPresenting {
    private(set) var isShown = false
    func show() { isShown = true }
    func close() { isShown = false }
}

@MainActor
@Suite("SystemMediaKeyService")
struct MediaKeyServiceTests {
    @Test func asksForPermissionOnlyOnStartAndWaitsForGrant() {
        let permission = MockAccessibilityPermission(isTrusted: false)
        let onboarding = SpyOnboarding()
        let service = SystemMediaKeyService(
            volume: MockVolumeController(),
            brightness: MockBrightnessController(),
            permission: permission,
            onboarding: onboarding
        )
        #expect(!onboarding.isShown)

        service.start()
        #expect(onboarding.isShown)
        #expect(!service.isIntercepting)

        permission.grant()
        #expect(!onboarding.isShown)
        service.stop()
        #expect(!service.isIntercepting)
    }

    @Test func stopClosesOnboardingAndIgnoresLaterGrant() {
        let permission = MockAccessibilityPermission(isTrusted: false)
        let onboarding = SpyOnboarding()
        let service = SystemMediaKeyService(
            volume: MockVolumeController(),
            brightness: MockBrightnessController(),
            permission: permission,
            onboarding: onboarding
        )
        service.start()
        service.stop()
        #expect(!onboarding.isShown)
        permission.grant()
        #expect(!service.isIntercepting)
    }

    @Test func broadcastsEventsToEverySubscriber() async {
        let service = MockMediaKeyService()
        var first = service.events().makeAsyncIterator()
        var second = service.events().makeAsyncIterator()
        service.send(.volume(level: 0.25, isMuted: false))
        #expect(await first.next() == .volume(level: 0.25, isMuted: false))
        #expect(await second.next() == .volume(level: 0.25, isMuted: false))
    }
}
