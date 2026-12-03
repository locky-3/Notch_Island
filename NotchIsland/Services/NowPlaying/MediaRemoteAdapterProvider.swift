import Foundation
import Observation
import OSLog

/// Zdarzenia stanu adaptera, na które reaguje `FallbackNowPlayingProvider`.
enum MediaRemoteAdapterEvent: Sendable, Equatable {
    /// Przyszła pierwsza poprawna linia od startu (także „nic nie gra”).
    case receivedData
    /// Proces zakończył się sam. `count` = liczba awarii z rzędu.
    case crashed(count: Int, reason: String)
    /// Adaptera nie da się uruchomić (brak w bundlu, błąd startu).
    case unavailable(reason: String)
}

/// Odczyt i sterowanie odtwarzaniem przez mediaremote-adapter (`/usr/bin/perl` ma
/// uprawnienie do MediaRemote, którego od macOS 15.4 nie mają zwykłe aplikacje).
///
/// Trzyma jeden proces `stream`. Po awarii uruchamia go ponownie z rosnącym opóźnieniem
/// (0,5 s, 1 s, 2 s… do 30 s). Licznik awarii zeruje się, gdy proces przeżyje 30 s.
@MainActor
@Observable
final class MediaRemoteAdapterProvider: NowPlayingProvider {
    private(set) var currentTrack: NowPlayingTrack?
    private(set) var isRunning = false

    /// Zdarzenia stanu adaptera (pierwsze dane, awarie). Ustawia je `FallbackNowPlayingProvider`.
    @ObservationIgnored var onEvent: (@MainActor (MediaRemoteAdapterEvent) -> Void)?

    @ObservationIgnored private let launcher: (any MediaRemoteAdapterLaunching)?
    @ObservationIgnored private let initialBackoff: Duration
    @ObservationIgnored private let maxBackoff: Duration
    @ObservationIgnored private let healthyRuntime: Duration
    @ObservationIgnored private var session: (any MediaRemoteAdapterSession)?
    @ObservationIgnored private var readTask: Task<Void, Never>?
    @ObservationIgnored private var restartTask: Task<Void, Never>?
    @ObservationIgnored private var positionTask: Task<Void, Never>?
    @ObservationIgnored private var consecutiveCrashes = 0
    @ObservationIgnored private var hasReceivedData = false

    nonisolated private static let logger = Logger(subsystem: "com.notchisland.NotchIsland", category: "MediaRemoteAdapter")

    /// - Parameter launcher: `nil` = adapter niedostępny (np. nie ma go w bundlu).
    init(
        launcher: (any MediaRemoteAdapterLaunching)? = MediaRemoteAdapterResources.bundled()
            .map(SystemMediaRemoteAdapterLauncher.init(resources:)),
        initialBackoff: Duration = .milliseconds(500),
        maxBackoff: Duration = .seconds(30),
        healthyRuntime: Duration = .seconds(30)
    ) {
        self.launcher = launcher
        self.initialBackoff = initialBackoff
        self.maxBackoff = maxBackoff
        self.healthyRuntime = healthyRuntime
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        consecutiveCrashes = 0
        hasReceivedData = false
        launch()
    }

    /// Zatrzymuje proces (SIGTERM) i timery. Wywoływane także przy zamykaniu aplikacji.
    func stop() {
        isRunning = false
        restartTask?.cancel()
        restartTask = nil
        readTask?.cancel()
        readTask = nil
        positionTask?.cancel()
        positionTask = nil
        session?.terminate()
        session = nil
        currentTrack = nil
    }

    func playPause() async { await run(["send", "2"]) }   // kMRTogglePlayPause
    func next() async { await run(["send", "4"]) }        // kMRNextTrack
    func previous() async { await run(["send", "5"]) }    // kMRPreviousTrack

    func seek(to position: TimeInterval) async {
        guard position.isFinite else { return }
        let clamped = max(0, currentTrack.map { min(position, $0.duration) } ?? position)
        await run(["seek", String(Int64(clamped * 1_000_000))])
    }

    // MARK: Proces

    private func launch() {
        guard isRunning else { return }
        guard let launcher else {
            report(.unavailable(reason: "adapter nie jest dołączony do aplikacji"))
            return
        }

        let session: any MediaRemoteAdapterSession
        do {
            session = try launcher.startStream()
        } catch {
            report(.unavailable(reason: "nie udało się uruchomić perl: \(error.localizedDescription)"))
            return
        }
        self.session = session
        let startedAt = ContinuousClock.now

        readTask = Task { [weak self] in
            // Parsowanie (w tym base64 okładki) poza main actorem.
            let updates = Self.parse(session.lines)
            for await track in updates {
                guard let self, !Task.isCancelled else { return }
                self.receive(track)
            }
            guard !Task.isCancelled else { return }
            self?.sessionEnded(session, runtime: ContinuousClock.now - startedAt)
        }
    }

    /// Zamienia linie na kolejne stany utworu; złe linie pomija (i loguje).
    nonisolated private static func parse(_ lines: AsyncStream<String>) -> AsyncStream<NowPlayingTrack?> {
        AsyncStream { continuation in
            let task = Task.detached {
                var parser = MediaRemoteAdapterParser()
                for await line in lines {
                    do {
                        continuation.yield(try parser.consume(line: line))
                    } catch {
                        logger.error("Nieprawidłowa linia adaptera: \(String(describing: error), privacy: .public)")
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func receive(_ track: NowPlayingTrack?) {
        if !hasReceivedData {
            hasReceivedData = true
            report(.receivedData)
        }
        if currentTrack != track { currentTrack = track }
        updatePositionTicker()
    }

    private func sessionEnded(_ ended: any MediaRemoteAdapterSession, runtime: Duration) {
        guard isRunning, session === ended else { return }
        session = nil
        readTask = nil
        positionTask?.cancel()
        positionTask = nil
        currentTrack = nil

        if runtime >= healthyRuntime { consecutiveCrashes = 0 }
        consecutiveCrashes += 1
        let status = ended.terminationStatus.map { "kod \($0)" } ?? "nieznany kod"
        Self.logger.error("Adapter zakończył się (\(status, privacy: .public)), awaria \(self.consecutiveCrashes) z rzędu")
        report(.crashed(count: consecutiveCrashes, reason: "proces adaptera zakończył się (\(status))"))

        // `onEvent` mógł zatrzymać adapter (fallback); wtedy nie restartujemy.
        guard isRunning else { return }
        let delay = backoff(forAttempt: consecutiveCrashes)
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.restartTask = nil
            self?.launch()
        }
    }

    /// Opóźnienie przed n-tym restartem: initial · 2^(n−1), najwyżej `maxBackoff`.
    func backoff(forAttempt attempt: Int) -> Duration {
        let factor = 1 << min(max(attempt - 1, 0), 16)
        return min(initialBackoff * factor, maxBackoff)
    }

    /// Adapter wysyła zmiany, a nie upływ czasu, więc przy odtwarzaniu przesuwamy pozycję co 1 s.
    private func updatePositionTicker() {
        guard currentTrack?.state == .playing else {
            positionTask?.cancel()
            positionTask = nil
            return
        }
        guard positionTask == nil else { return }
        positionTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                guard let track = self.currentTrack, track.state == .playing else {
                    self.positionTask = nil
                    return
                }
                let position = track.duration > 0 ? min(track.position + 1, track.duration) : track.position + 1
                self.currentTrack = NowPlayingTrack(
                    bundleIdentifier: track.bundleIdentifier, title: track.title, artist: track.artist,
                    album: track.album, duration: track.duration, position: position,
                    state: track.state, artwork: track.artwork
                )
            }
        }
    }

    private func run(_ arguments: [String]) async {
        guard isRunning, let launcher else { return }
        let status = await launcher.run(arguments)
        if status != 0 {
            Self.logger.error("Komenda adaptera \(arguments.joined(separator: " "), privacy: .public) zwróciła \(status)")
        }
    }

    private func report(_ event: MediaRemoteAdapterEvent) {
        if case .unavailable(let reason) = event {
            Self.logger.error("Adapter niedostępny: \(reason, privacy: .public)")
        }
        onEvent?(event)
    }
}
