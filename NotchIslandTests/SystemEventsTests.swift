import AppKit
import Testing
@testable import NotchIsland

@MainActor
@Suite("Zdarzenia systemowe")
struct SystemEventsTests {
    private func makeModule(_ settings: SettingsStore = .ephemeral()) -> (SystemEventsModule, MockSystemEventsService) {
        let service = MockSystemEventsService()
        return (SystemEventsModule(service: service, settings: settings), service)
    }

    @Test func clipboardIsClassifiedByTypeOnly() {
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        #expect(SystemEventsService.classify([.string, concealed]) == .password)
        #expect(SystemEventsService.classify([.fileURL, .string]) == .file)
        #expect(SystemEventsService.classify([.png]) == .image)
        #expect(SystemEventsService.classify([.string]) == .text)
        #expect(SystemEventsService.classify([.string, .init("org.nspasteboard.TransientType")]) == nil)
        #expect(SystemEventsService.classify([]) == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func eventShowsShortActivityAndReplaysForNextOne() async {
        let (module, service) = makeModule()
        var updates = module.activityUpdates.makeAsyncIterator()
        module.start()
        #expect(service.isRunning)

        service.send(.appLaunched(name: "Safari", bundleURL: nil))
        guard case .show(let first)? = await updates.next() else { Issue.record("brak aktywności"); return }
        #expect(first.key == SystemEventsModule.eventKey)
        #expect(first.lifetime == .timed(SystemEventsModule.eventDuration))
        #expect(module.compactWidth(for: first) > IslandMetrics.compactSideWidth)

        service.send(.copied(.password, appName: "Hasła", bundleURL: nil))
        guard case .show(let second)? = await updates.next() else { Issue.record("brak aktywności"); return }
        #expect(second.id == first.id)
        #expect(module.eventCount == 2)   // nowe zdarzenie odgrywa animację od nowa
        #expect(module.lastEvent == .copied(.password, appName: "Hasła", bundleURL: nil))

        module.stop()
        #expect(!service.isRunning)
        #expect(await updates.next() == .endAll)
    }

    @Test func disabledKindsAreIgnored() {
        let settings = SettingsStore.ephemeral()
        settings.setEventKind(.clipboard, enabled: false)
        let (module, service) = makeModule(settings)
        module.start()
        service.send(.copied(.text, appName: nil, bundleURL: nil))
        #expect(module.lastEvent == nil)
        service.send(.screenUnlocked)
        #expect(module.lastEvent == .screenUnlocked)
        module.stop()
    }

    @Test(arguments: SystemEventKind.allCases)
    func eachEventSettingControlsItsIndicator(kind: SystemEventKind) {
        let event: SystemEvent = switch kind {
        case .appLaunch: .appLaunched(name: "Safari", bundleURL: nil)
        case .audioDevice: .audioOutputConnected(name: "AirPods", isBluetooth: true)
        case .microphone: .microphoneInUse(true)
        case .camera: .cameraInUse(true)
        case .screenUnlock: .screenUnlocked
        case .clipboard: .copied(.text, appName: nil, bundleURL: nil)
        }
        let settings = SettingsStore.ephemeral()
        let (module, service) = makeModule(settings)
        module.start()
        defer { module.stop() }

        settings.setEventKind(kind, enabled: false)
        service.send(event)
        #expect(module.lastEvent == nil)
        #expect(module.eventCount == 0)
        #expect(!module.isMicrophoneInUse && !module.isCameraInUse)

        settings.setEventKind(kind, enabled: true)
        service.send(event)
        switch kind {
        case .microphone:
            #expect(module.isMicrophoneInUse)
        case .camera:
            #expect(module.isCameraInUse)
        default:
            #expect(module.lastEvent == event)
            #expect(module.eventCount == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func cameraAndMicrophoneStayVisibleWhileInUse() async {
        let (module, service) = makeModule()
        var updates = module.activityUpdates.makeAsyncIterator()
        module.start()

        service.send(.cameraInUse(true))
        guard case .show(let privacy)? = await updates.next() else { Issue.record("brak aktywności"); return }
        #expect(privacy.key == SystemEventsModule.privacyKey)
        #expect(privacy.lifetime == .continuous)
        // Wskaźnik już widać: kolejne urządzenie nie wysyła drugiego „show”.
        service.send(.microphoneInUse(true))
        #expect(module.isCameraInUse && module.isMicrophoneInUse)

        service.send(.cameraInUse(false))
        #expect(!module.isCameraInUse && module.isMicrophoneInUse)
        service.send(.microphoneInUse(false))
        #expect(await updates.next() == .end(key: SystemEventsModule.privacyKey))
        module.stop()
    }

    @Test(.timeLimit(.minutes(1)))
    func disablingCameraAndMicrophoneClearsIndicatorsImmediately() async {
        let settings = SettingsStore.ephemeral()
        let (module, service) = makeModule(settings)
        var updates = module.activityUpdates.makeAsyncIterator()
        module.start()
        service.send(.cameraInUse(true))
        service.send(.microphoneInUse(true))
        guard case .show? = await updates.next() else { Issue.record("brak wskaźnika"); return }

        // Bez kolejnego zdarzenia z urządzenia: samo ustawienie gasi wskaźniki.
        settings.setEventKind(.camera, enabled: false)
        settings.setEventKind(.microphone, enabled: false)
        #expect(await updates.next() == .end(key: SystemEventsModule.privacyKey))
        #expect(!module.isCameraInUse && !module.isMicrophoneInUse)

        // Ponowne włączenie, gdy kamera nadal działa, przywraca wskaźnik.
        settings.setEventKind(.camera, enabled: true)
        guard case .show(let again)? = await updates.next() else { Issue.record("brak wskaźnika"); return }
        #expect(again.key == SystemEventsModule.privacyKey)
        #expect(module.isCameraInUse && !module.isMicrophoneInUse)
        module.stop()
    }

    @Test func presentationNeverIncludesCopiedContent() {
        let password = EventPresentation(.copied(.password, appName: "Hasła", bundleURL: nil))
        #expect(password.title == "Skopiowano hasło")
        #expect(password.compactText == "Hasło")
        #expect(password.subtitle == "z aplikacji Hasła")
        #expect(EventPresentation(.screenUnlocked).compactText == nil)
        #expect(EventPresentation.audioSymbol(name: "AirPods Pro użytkownika", bluetooth: true) == "airpodspro")
        // Szerokość pola dopasowana do napisu, w granicach.
        let short = EventPresentation.compactSideWidth(for: "Notes")
        let long = EventPresentation.compactSideWidth(for: "Ustawienia systemowe")
        #expect(short < long)
        #expect(short >= 52 && long <= 132)
        #expect(EventPresentation.compactSideWidth(for: nil) == IslandMetrics.compactSideWidth)
        #expect(EventPresentation.audioSymbol(name: "Sony WH-1000XM5", bluetooth: true) == "headphones")
    }
}

@MainActor
@Suite("Karta zdarzenia")
struct SystemEventAlertTests {
    private static let notchedScreen = NotchGeometry(
        screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        safeAreaTop: 32,
        auxiliaryTopLeftArea: CGRect(x: 0, y: 950, width: 663.5, height: 32),
        auxiliaryTopRightArea: CGRect(x: 848.5, y: 950, width: 663.5, height: 32)
    )

    @Test func appLaunchDropsDownAsFittedCardWithoutHover() {
        let model = IslandViewModel(settings: .ephemeral())
        model.updateGeometry(Self.notchedScreen)
        let service = MockSystemEventsService()
        let events = SystemEventsModule(service: service, settings: .ephemeral())
        model.setModules([events])
        service.send(.appLaunched(name: "Calculator", bundleURL: nil))
        let launch = Activity(moduleID: events.id, key: SystemEventsModule.eventKey, priority: .medium, lifetime: .timed(.seconds(2.5)))
        model.apply(.show(launch), from: events.id)

        #expect(model.state == .expanded)            // bez najechania
        #expect(model.selectedModule?.id == events.id)
        #expect(model.bodySize.height == 32 + EventPresentation.alertHeight)
        #expect(model.bodySize.width < IslandMetrics.expandedMinWidth)

        model.apply(.end(key: SystemEventsModule.eventKey), from: events.id)
        #expect(model.state == .collapsed)
        model.stopModules()
    }

    @Test func unlockStaysNextToNotch() {
        let model = IslandViewModel(settings: .ephemeral())
        let service = MockSystemEventsService()
        let events = SystemEventsModule(service: service, settings: .ephemeral())
        model.setModules([events])
        service.send(.screenUnlocked)
        model.apply(.show(Activity(moduleID: events.id, key: SystemEventsModule.eventKey, priority: .medium, lifetime: .timed(.seconds(2)))), from: events.id)
        #expect(model.state == .compact)
        model.stopModules()
    }

    @Test func cardWidthFollowsText() {
        let short = EventPresentation(.appLaunched(name: "Notes", bundleURL: nil)).alertSize.width
        let long = EventPresentation(.appLaunched(name: "Ustawienia systemowe i coś jeszcze dłuższego", bundleURL: nil)).alertSize.width
        #expect(short == 240)
        #expect(long <= 380)
        #expect(short < long)
    }
}
