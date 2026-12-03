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

    var activityUpdates: AsyncStream<ActivityUpdate> { activities.updates }

    init(service: any SystemEventsServicing = SystemEventsService(), settings: SettingsStore = .shared) {
        self.service = service
        self.settings = settings
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        service.start { [weak self] event in self?.handle(event) }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        service.stop()
        lastEvent = nil
        isMicrophoneInUse = false
        isCameraInUse = false
        activities.endAll()
    }

    func handle(_ event: SystemEvent) {
        switch event {
        case .microphoneInUse(let inUse):
            isMicrophoneInUse = inUse && settings.isEventKindEnabled(.microphone)
            updatePrivacyActivity()
        case .cameraInUse(let inUse):
            isCameraInUse = inUse && settings.isEventKindEnabled(.camera)
            updatePrivacyActivity()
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

    private func updatePrivacyActivity() {
        if isMicrophoneInUse || isCameraInUse {
            activities.show(Self.privacyKey, priority: .low, lifetime: .continuous)
        } else {
            activities.end(Self.privacyKey)
        }
    }

    // MARK: Widoki

    /// Niska pigułka: ikona i dwie linijki tekstu.
    var expandedSize: CGSize { CGSize(width: 320, height: 66) }

    func compactWidth(for activity: Activity) -> CGFloat {
        guard activity.key == Self.eventKey, let lastEvent else { return IslandMetrics.compactSideWidth }
        return EventPresentation(lastEvent).compactText == nil ? IslandMetrics.compactSideWidth : 96
    }

    func compactLeading(for activity: Activity) -> some View {
        Group {
            if activity.key == Self.privacyKey {
                PrivacyIcons(microphone: isMicrophoneInUse, camera: isCameraInUse)
            } else if let lastEvent {
                EventIcon(presentation: EventPresentation(lastEvent), size: 20)
                    .id(eventCount)
                    .transition(.islandContent)
            }
        }
        .padding(.leading, 6)
    }

    func compactTrailing(for activity: Activity) -> some View {
        Group {
            if activity.key == Self.privacyKey {
                Circle()
                    .fill(isCameraInUse ? .green : .orange)
                    .frame(width: 7, height: 7)
            } else if let lastEvent, let text = EventPresentation(lastEvent).compactText {
                Text(text)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .id(eventCount)
                    .transition(.islandContent)
            }
        }
        .padding(.trailing, 8)
    }

    func expandedView() -> some View {
        SystemEventExpandedView(module: self)
    }
}
