import SwiftUI

/// Krótkie animacje zdarzeń systemowych, jak w Dynamic Island: uruchomienie aplikacji,
/// podłączenie słuchawek, odblokowanie ekranu, skopiowanie (także hasła). Mikrofon i kamera
/// w użyciu to stała, dyskretna aktywność, dopóki działają.
@MainActor
@Observable
final class SystemEventsModule: IslandModule {
    static let eventKey = "event"
    static let privacyKey = "privacy"
    static let eventDuration: Duration = .seconds(2.5)

    let id = "events"
    let name = "Zdarzenia systemowe"
    let systemImage = "sparkles"

    private(set) var lastEvent: SystemEvent?
    /// Rośnie z każdym zdarzeniem: widoki dostają nową tożsamość i odgrywają wejście od nowa
    /// (aktywność ma ten sam klucz, więc wyspa sama by ich nie podmieniła).
    private(set) var eventCount = 0
    private(set) var isMicrophoneInUse = false
    private(set) var isCameraInUse = false

    @ObservationIgnored private let service: any SystemEventsServicing
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let activities = ActivityChannel(moduleID: "events")
    @ObservationIgnored private var isRunning = false
    /// Stan urządzeń z systemu, niezależnie od ustawień; widoczny stan to ten i ustawienie.
    @ObservationIgnored private var microphoneRunning = false
    @ObservationIgnored private var cameraRunning = false
    @ObservationIgnored private var isPrivacyShown = false

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    init(service: any SystemEventsServicing = SystemEventsService(), settings: SettingsStore = .shared) {
        self.service = service
        self.settings = settings
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        observeEventSettings()
        service.start { [weak self] event in self?.handle(event) }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        service.stop()
        lastEvent = nil
        microphoneRunning = false
        cameraRunning = false
        isMicrophoneInUse = false
        isCameraInUse = false
        isPrivacyShown = false
        activities.endAll()
    }

    func handle(_ event: SystemEvent) {
        switch event {
        case .microphoneInUse(let inUse):
            microphoneRunning = inUse
            applyPrivacySettings()
        case .cameraInUse(let inUse):
            cameraRunning = inUse
            applyPrivacySettings()
        default:
            guard settings.isEventKindEnabled(event.kind) else { return }
            withAnimation(IslandViewModel.animation) {
                lastEvent = event
                eventCount += 1
            }
            // Ten sam klucz: nowe zdarzenie zastępuje poprzednie i odgrywa animację od nowa.
            activities.show(Self.eventKey, priority: .medium, lifetime: .timed(Self.eventDuration))
        }
    }

    /// Ustawienia działają od razu: wyłączenie kamery albo mikrofonu w trakcie użycia
    /// gasi wskaźnik, a wyłączenie rodzaju bieżącego zdarzenia chowa jego kartę.
    private func observeEventSettings() {
        guard isRunning else { return }
        withObservationTracking {
            _ = settings.disabledEventKinds
        } onChange: { [weak self] in
            // onChange przychodzi przed zapisem nowej wartości.
            Task { @MainActor [weak self] in
                // Jawne self: Swift 6.1 (Xcode 16.4 w CI) nie przyjmuje tu niejawnego.
                guard let self, self.isRunning else { return }
                self.applyPrivacySettings()
                if let lastEvent = self.lastEvent, !self.settings.isEventKindEnabled(lastEvent.kind) {
                    self.activities.end(Self.eventKey)
                }
                self.observeEventSettings()
            }
        }
    }

    private func applyPrivacySettings() {
        isMicrophoneInUse = microphoneRunning && settings.isEventKindEnabled(.microphone)
        isCameraInUse = cameraRunning && settings.isEventKindEnabled(.camera)
        let visible = isMicrophoneInUse || isCameraInUse
        guard visible != isPrivacyShown else { return }
        isPrivacyShown = visible
        if visible {
            activities.show(Self.privacyKey, priority: .low, lifetime: .continuous)
        } else {
            activities.end(Self.privacyKey)
        }
    }

    // MARK: Widoki

    /// Uruchomienie aplikacji, słuchawki i schowek wysuwają się na chwilę jako mała karta
    /// pod notchem (jak alert „AirPods połączone” w iPhonie). Odblokowanie zostaje kłódką
    /// obok notcha, a kamera i mikrofon kropką.
    func presentsExpanded(_ activity: Activity) -> Bool {
        guard activity.key == Self.eventKey, let lastEvent else { return false }
        return EventPresentation(lastEvent).isAlert
    }

    /// Karta dopasowana do tekstu: ikona i dwie linijki, bez pustych pól.
    var expandedSize: CGSize {
        guard let lastEvent else { return CGSize(width: 300, height: EventPresentation.alertHeight) }
        return EventPresentation(lastEvent).alertSize
    }

    func compactWidth(for activity: Activity) -> CGFloat {
        guard activity.key == Self.eventKey, let lastEvent else { return IslandMetrics.compactSideWidth }
        return EventPresentation.compactSideWidth(for: EventPresentation(lastEvent).compactText)
    }

    func compactLeading(for activity: Activity) -> some View {
        Group {
            if activity.key == Self.privacyKey {
                PrivacyIcons(microphone: isMicrophoneInUse, camera: isCameraInUse)
            } else if let lastEvent {
                EventIcon(presentation: EventPresentation(lastEvent), size: 22)
                    .id(eventCount)
                    .transition(.islandContent)
            }
        }
        .padding(.leading, EventPresentation.compactEdgeInset)
    }

    func compactTrailing(for activity: Activity) -> some View {
        Group {
            if activity.key == Self.privacyKey {
                Circle()
                    .fill(isCameraInUse ? .green : .orange)
                    .frame(width: 7, height: 7)
            } else if let lastEvent, let text = EventPresentation(lastEvent).compactText {
                EventLabel(text: text)
                    .id(eventCount)
                    .transition(.islandContent)
            }
        }
        .padding(.trailing, EventPresentation.compactEdgeInset + 2)
    }

    func expandedView() -> some View {
        SystemEventExpandedView(module: self)
    }
}
