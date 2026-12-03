import AppKit
import Observation

@MainActor
@Observable
final class AppleScriptNowPlayingProvider: NowPlayingProvider {
    private(set) var currentTrack: NowPlayingTrack?

    private let executor: any AppleScriptExecuting
    @ObservationIgnored private var observers: [Task<Void, Never>] = []
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refreshRequested = false
    @ObservationIgnored private let clock = ContinuousClock()
    @ObservationIgnored private var nextRefresh: ContinuousClock.Instant?

    init(executor: any AppleScriptExecuting = SystemAppleScriptExecutor()) {
        self.executor = executor
    }

    deinit {
        observers.forEach { $0.cancel() }
        refreshTask?.cancel()
    }

    func start() {
        guard observers.isEmpty else { return }
        let players = DistributedNotificationCenter.default()
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            observe(players, .init("com.spotify.client.PlaybackStateChanged")),
            observe(players, .init("com.apple.Music.playerInfo")),
            observe(players, .init("com.apple.iTunes.playerInfo")),
            observe(workspace, NSWorkspace.didLaunchApplicationNotification, workspaceEvent: true),
            observe(workspace, NSWorkspace.didTerminateApplicationNotification, workspaceEvent: true)
        ]
        requestRefresh()
    }

    func stop() {
        observers.forEach { $0.cancel() }
        observers.removeAll()
        refreshTask?.cancel()
        refreshTask = nil
        refreshRequested = false
        currentTrack = nil
    }

    func playPause() async { await send(.playPause) }
    func next() async { await send(.next) }
    func previous() async { await send(.previous) }

    func seek(to position: TimeInterval) async {
        guard position.isFinite, let currentTrack else { return }
        await send(.seek(min(max(0, position), currentTrack.duration)))
    }

    func readCurrentTrack() async -> NowPlayingTrack? {
        var candidates: [NowPlayingTrack] = []
        for source in NowPlayingSource.allCases {
            guard !Task.isCancelled else { return nil }
            if let raw = await executor.read(from: source), let track = Self.parse(raw, source: source) {
                candidates.append(track)
            }
        }

        let preferredSource = currentTrack?.source
        return candidates.first { $0.state == .playing && $0.source == preferredSource }
            ?? candidates.first { $0.state == .playing }
            ?? candidates.first { $0.source == preferredSource }
            ?? candidates.first
    }

    private func observe(
        _ center: NotificationCenter,
        _ name: Notification.Name,
        workspaceEvent: Bool = false
    ) -> Task<Void, Never> {
        Task { [weak self] in
            for await notification in center.notifications(named: name) {
                if workspaceEvent {
                    guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                          let id = app.bundleIdentifier,
                          NowPlayingSource(rawValue: id) != nil else { continue }
                }
                self?.requestRefresh()
            }
        }
    }

    private func requestRefresh() {
        guard !observers.isEmpty else { return }
        refreshRequested = true
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                if let deadline = self?.nextRefresh {
                    do { try await ContinuousClock().sleep(until: deadline) } catch { return }
                }
                guard let self, !Task.isCancelled else { return }
                refreshRequested = false
                nextRefresh = clock.now.advanced(by: .seconds(1))
                let track = await readCurrentTrack()
                guard !Task.isCancelled else { return }
                if currentTrack != track { currentTrack = track }
                if !refreshRequested && track?.state != .playing {
                    refreshTask = nil
                    return
                }
            }
        }
    }

    private func send(_ command: NowPlayingCommand) async {
        guard !observers.isEmpty, let source = currentTrack?.source else { return }
        await executor.send(command, to: source)
        requestRefresh()
    }

    private static func parse(_ raw: AppleScriptTrack, source: NowPlayingSource) -> NowPlayingTrack? {
        guard !raw.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let state = PlaybackState(rawValue: raw.state.lowercased()),
              raw.duration.isFinite, raw.duration >= 0, raw.position.isFinite else { return nil }

        let duration = source == .spotify ? raw.duration / 1_000 : raw.duration
        var artwork: NowPlayingArtwork?
        switch source {
        case .spotify:
            if let address = raw.artworkURL, let url = URL(string: address),
               let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme), url.host != nil {
                artwork = .url(url)
            }
        case .music:
            if let data = raw.artworkData, !data.isEmpty { artwork = .data(data) }
        }

        return NowPlayingTrack(
            bundleIdentifier: source.rawValue, title: raw.title, artist: raw.artist, album: raw.album,
            duration: duration, position: min(max(0, raw.position), duration),
            state: state, artwork: artwork
        )
    }
}
