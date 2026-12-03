import Foundation
@testable import NotchIsland

/// Proces adaptera sterowany z testu.
final class FakeAdapterSession: MediaRemoteAdapterSession, @unchecked Sendable {
    let lines: AsyncStream<String>
    private let continuation: AsyncStream<String>.Continuation
    private let lock = NSLock()
    private var status: Int32?
    private(set) var wasTerminated = false

    init() {
        (lines, continuation) = AsyncStream.makeStream(of: String.self)
    }

    var terminationStatus: Int32? { lock.withLock { status } }

    func send(_ line: String) { continuation.yield(line) }

    /// Symuluje awarię procesu.
    func crash(status: Int32 = 1) {
        lock.withLock { self.status = status }
        continuation.finish()
    }

    func terminate() {
        lock.withLock {
            wasTerminated = true
            status = 15
        }
        continuation.finish()
    }
}

final class FakeAdapterLauncher: MediaRemoteAdapterLaunching, @unchecked Sendable {
    private let lock = NSLock()
    private var _sessions: [FakeAdapterSession] = []
    private var _commands: [[String]] = []
    var failsToStart = false

    var sessions: [FakeAdapterSession] { lock.withLock { _sessions } }
    var commands: [[String]] { lock.withLock { _commands } }

    func startStream() throws -> any MediaRemoteAdapterSession {
        if failsToStart { throw CocoaError(.executableNotLoadable) }
        let session = FakeAdapterSession()
        lock.withLock { _sessions.append(session) }
        return session
    }

    func run(_ arguments: [String]) async -> Int32 {
        lock.withLock { _commands.append(arguments) }
        return 0
    }
}

/// Provider AppleScript do testów fallbacku: liczy start/stop.
@MainActor
@Observable
final class SpyNowPlayingProvider: NowPlayingProvider {
    var currentTrack: NowPlayingTrack?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var playPauseCount = 0

    func start() { startCount += 1 }
    func stop() { stopCount += 1 }
    func playPause() async { playPauseCount += 1 }
    func next() async {}
    func previous() async {}
    func seek(to position: TimeInterval) async {}
}

enum AdapterFixtures {
    static let nothingPlaying = #"{"type":"data","diff":false,"payload":{}}"#
    static let spotifyPaused = """
    {"type":"data","diff":false,"payload":{"title":"Utwór","bundleIdentifier":"com.spotify.client",\
    "playing":false,"duration":200,"elapsedTime":10}}
    """
}

/// Czeka, aż warunek się spełni (zdarzenia z procesów przychodzą asynchronicznie).
@MainActor
func eventually(timeout: Duration = .seconds(2), _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        if ContinuousClock.now >= deadline { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}
