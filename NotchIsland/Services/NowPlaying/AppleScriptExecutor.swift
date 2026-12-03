import AppKit
import Carbon
import OSAKit
import OSLog

struct AppleScriptTrack: Sendable {
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let position: Double
    let state: String
    var artworkURL: String? = nil
    var artworkData: Data? = nil
}

enum NowPlayingCommand: Sendable {
    case playPause
    case next
    case previous
    case seek(TimeInterval)

    var script: String {
        switch self {
        case .playPause: "playpause"
        case .next: "next track"
        case .previous: "previous track"
        case .seek(let position): "set player position to \(position)"
        }
    }
}

protocol AppleScriptExecuting: Sendable {
    func read(from source: NowPlayingSource) async -> AppleScriptTrack?
    func send(_ command: NowPlayingCommand, to source: NowPlayingSource) async
}

struct RunningPlayer: Sendable {
    let pid: pid_t
    let bundleURL: URL
}

struct SystemAppleScriptExecutor: AppleScriptExecuting {
    private static let queue = DispatchQueue(label: "com.notchisland.now-playing.applescript")
    private static let logger = Logger(subsystem: "com.notchisland.NotchIsland", category: "NowPlaying")
    private let runningProcess: @Sendable (NowPlayingSource) -> RunningPlayer?

    init(runningProcess: @escaping @Sendable (NowPlayingSource) -> RunningPlayer? = { source in
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: source.rawValue)
            .first(where: { !$0.isTerminated }), let url = app.bundleURL else { return nil }
        return RunningPlayer(pid: app.processIdentifier, bundleURL: url)
    }) {
        self.runningProcess = runningProcess
    }

    func read(from source: NowPlayingSource) async -> AppleScriptTrack? {
        let artwork = switch source {
        case .spotify: "set cover to artwork url of currentSongValue"
        case .music: "set cover to raw data of artwork 1 of currentSongValue"
        }
        let body = """
        set playbackState to (player state) as text
        set currentSongValue to current track
        if currentSongValue is missing value then return missing value
        set cover to missing value
        try
            \(artwork)
        end try
        return {name of currentSongValue, artist of currentSongValue, album of currentSongValue, duration of currentSongValue, player position, playbackState, cover}
        """

        return await execute(body, for: source) { result in
            guard result.numberOfItems == 7,
                  let title = result.atIndex(1)?.stringValue,
                  let duration = result.atIndex(4)?.doubleValue,
                  let position = result.atIndex(5)?.doubleValue,
                  let state = result.atIndex(6)?.stringValue else { return nil }

            let cover = result.atIndex(7)
            let hasArtwork = cover?.typeCodeValue != 0x6D736E67 // 'msng'
            return AppleScriptTrack(
                title: title,
                artist: result.atIndex(2)?.stringValue ?? "",
                album: result.atIndex(3)?.stringValue ?? "",
                duration: duration,
                position: position,
                state: state,
                artworkURL: source == .spotify && hasArtwork ? cover?.stringValue : nil,
                artworkData: source == .music && hasArtwork ? cover?.data : nil
            )
        }
    }

    func send(_ command: NowPlayingCommand, to source: NowPlayingSource) async {
        let _: Bool? = await execute(command.script, for: source) { _ in true }
    }

    private func execute<Value: Sendable>(
        _ body: String,
        for source: NowPlayingSource,
        decode: @escaping @Sendable (NSAppleEventDescriptor) -> Value?
    ) async -> Value? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
            Self.queue.async {
                guard let player = runningProcess(source),
                      let language = OSALanguage(forName: "AppleScript") else {
                    continuation.resume(returning: nil)
                    return
                }

                let path = player.bundleURL.path
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                let instance = OSALanguageInstance(language: language)
                let script = OSAScript(source: """
                using terms from application "\(path)"
                    tell current application
                        with timeout of 3 seconds
                            \(body)
                        end timeout
                    end tell
                end using terms from
                """, from: nil, languageInstance: instance, using: [])
                var error: NSDictionary?
                // Read terminology from the bundle at compile time. During
                // execution send events only to the PID found by AppKit.
                let context = UnsafeMutableRawPointer(bitPattern: Int(player.pid))
                let compiled = script.compileAndReturnError(&error)
                let configured = compiled && OSASetSendProc(instance.componentInstance, Self.sendEvent, context) == noErr
                let result = configured ? script.executeAndReturnError(&error) : nil
                if let error {
                    Self.logger.debug("AppleScript failed for \(source.rawValue, privacy: .public): \(String(describing: error[OSAScriptErrorNumber]), privacy: .public)")
                }
                continuation.resume(returning: result.flatMap(decode))
            }
        }
    }

    private static let sendEvent: OSASendUPP = { event, reply, mode, _, timeout, _, _, pid in
        guard let event, let reply, let pid else { return OSErr(paramErr) }

        let target = NSAppleEventDescriptor(processIdentifier: pid_t(Int(bitPattern: pid)))
        var addressedEvent = AppleEvent()
        let copyStatus = AEDuplicateDesc(event, &addressedEvent)
        guard copyStatus == noErr else { return OSErr(copyStatus) }
        defer { AEDisposeDesc(&addressedEvent) }

        let addressStatus = AEPutAttributeDesc(&addressedEvent, AEKeyword(keyAddressAttr), target.aeDesc)
        guard addressStatus == noErr else { return OSErr(addressStatus) }
        return OSErr(AESendMessage(&addressedEvent, reply, mode | AESendMode(kAEDontReconnect), Int(timeout)))
    }

}
