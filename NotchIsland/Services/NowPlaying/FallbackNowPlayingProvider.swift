import Foundation
import Observation
import OSLog

/// Źródło danych o muzyce wybrane w ustawieniach.
enum NowPlayingSourceMode: String, CaseIterable, Sendable {
    /// mediaremote-adapter, a gdy zawiedzie: AppleScript.
    case auto
    /// Tylko AppleScript (Spotify i Muzyka).
    case appleScriptOnly

    static let defaultsKey = "nowPlayingSourceMode"

    static func current(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .auto
    }

    var title: String {
        switch self {
        case .auto: "Automatycznie"
        case .appleScriptOnly: "Tylko AppleScript"
        }
    }
}

/// Provider dla modułu Muzyka: najpierw mediaremote-adapter (widzi też przeglądarki),
/// a gdy ten nie przyśle danych w 5 s albo padnie 3 razy z rzędu: AppleScript.
/// Przełączenie jest trwałe do następnego `start()` i trafia do logu z powodem.
@MainActor
@Observable
final class FallbackNowPlayingProvider: NowPlayingProvider {
    enum ActiveProvider: Sendable, Equatable {
        case adapter
        case appleScript
    }

    private(set) var active: ActiveProvider?
    /// Dlaczego używamy AppleScript; `nil`, gdy działa adapter albo tak wybrano w ustawieniach.
    private(set) var fallbackReason: String?

    var currentTrack: NowPlayingTrack? {
        switch active {
        case .adapter: adapter.currentTrack
        case .appleScript: appleScript.currentTrack
        case nil: nil
        }
    }

    @ObservationIgnored private let adapter: MediaRemoteAdapterProvider
    @ObservationIgnored private let appleScript: any NowPlayingProvider
    @ObservationIgnored private let mode: @MainActor () -> NowPlayingSourceMode
    @ObservationIgnored private let firstDataTimeout: Duration
    @ObservationIgnored private let maxCrashes: Int
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?
    @ObservationIgnored private var startedMode: NowPlayingSourceMode?
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?

    private static let logger = Logger(subsystem: "com.notchisland.NotchIsland", category: "NowPlaying")

    init(
        adapter: MediaRemoteAdapterProvider = MediaRemoteAdapterProvider(),
        appleScript: any NowPlayingProvider = AppleScriptNowPlayingProvider(),
        mode: @escaping @MainActor () -> NowPlayingSourceMode = { SettingsStore.shared.nowPlayingSourceMode },
        firstDataTimeout: Duration = .seconds(5),
        maxCrashes: Int = 3
    ) {
        self.adapter = adapter
        self.appleScript = appleScript
        self.mode = mode
        self.firstDataTimeout = firstDataTimeout
        self.maxCrashes = maxCrashes
    }

    func start() {
        guard active == nil else { return }
        let mode = mode()
        startedMode = mode
        observeSettings()

        switch mode {
        case .appleScriptOnly:
            fallbackReason = nil
            active = .appleScript
            appleScript.start()
        case .auto:
            fallbackReason = nil
            active = .adapter
            adapter.onEvent = { [weak self] event in self?.handle(event) }
            adapter.start()
            timeoutTask = Task { [weak self, firstDataTimeout] in
                try? await Task.sleep(for: firstDataTimeout)
                guard !Task.isCancelled else { return }
                self?.fallBack(reason: "adapter nie przysłał danych w ciągu \(firstDataTimeout)")
            }
        }
    }

    func stop() {
        timeoutTask?.cancel()
        timeoutTask = nil
        adapter.onEvent = nil
        adapter.stop()
        appleScript.stop()
        active = nil
        startedMode = nil
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        defaultsObserver = nil
    }

    /// Uruchamia źródło od nowa, np. po zmianie ustawienia.
    func restart() {
        guard active != nil else { return }
        stop()
        start()
    }

    func playPause() async { await activeProvider?.playPause() }
    func next() async { await activeProvider?.next() }
    func previous() async { await activeProvider?.previous() }
    func seek(to position: TimeInterval) async { await activeProvider?.seek(to: position) }

    private var activeProvider: (any NowPlayingProvider)? {
        switch active {
        case .adapter: adapter
        case .appleScript: appleScript
        case nil: nil
        }
    }

    private func handle(_ event: MediaRemoteAdapterEvent) {
        guard active == .adapter else { return }
        switch event {
        case .receivedData:
            timeoutTask?.cancel()
            timeoutTask = nil
        case .crashed(let count, let reason):
            if count >= maxCrashes {
                fallBack(reason: "\(reason); \(count) awarie z rzędu")
            }
        case .unavailable(let reason):
            fallBack(reason: reason)
        }
    }

    private func fallBack(reason: String) {
        guard active == .adapter else { return }
        Self.logger.notice("Przełączam źródło muzyki na AppleScript: \(reason, privacy: .public)")
        timeoutTask?.cancel()
        timeoutTask = nil
        adapter.onEvent = nil
        adapter.stop()
        fallbackReason = reason
        active = .appleScript
        appleScript.start()
    }

    /// Zmiana „Auto / Tylko AppleScript” w ustawieniach działa od razu
    /// (`SettingsStore` zapisuje ją w `UserDefaults`).
    private func observeSettings() {
        guard defaultsObserver == nil else { return }
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let started = self.startedMode, started != self.mode() else { return }
                self.restart()
            }
        }
    }
}
