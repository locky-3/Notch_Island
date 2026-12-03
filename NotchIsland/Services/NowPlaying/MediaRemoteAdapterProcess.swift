import Foundation
import OSLog

/// Uruchamia skrypt adaptera. Protokół pozwala podmienić procesy w testach.
protocol MediaRemoteAdapterLaunching: Sendable {
    /// Startuje `stream`. Strumień linii kończy się, gdy proces się zakończy.
    func startStream() throws -> any MediaRemoteAdapterSession
    /// Uruchamia krótką komendę (`send`, `seek`) i czeka na jej koniec. Zwraca kod wyjścia.
    func run(_ arguments: [String]) async -> Int32
}

protocol MediaRemoteAdapterSession: AnyObject, Sendable {
    var lines: AsyncStream<String> { get }
    /// Kod wyjścia; `nil`, dopóki proces działa.
    var terminationStatus: Int32? { get }
    func terminate()
}

/// Pliki adaptera w bundlu aplikacji.
struct MediaRemoteAdapterResources: Sendable, Equatable {
    static let perlPath = "/usr/bin/perl"

    let scriptURL: URL
    let frameworkURL: URL

    /// `nil`, gdy adapter nie został dołączony do aplikacji.
    static func bundled(in bundle: Bundle = .main) -> Self? {
        guard let script = bundle.url(forResource: "mediaremote-adapter", withExtension: "pl"),
              let framework = bundle.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework"),
              FileManager.default.fileExists(atPath: framework.path) else {
            return nil
        }
        return Self(scriptURL: script, frameworkURL: framework)
    }

    func arguments(_ command: [String]) -> [String] {
        [scriptURL.path, frameworkURL.path] + command
    }
}

struct SystemMediaRemoteAdapterLauncher: MediaRemoteAdapterLaunching {
    /// Bez `--no-diff`: diffy oszczędzają ponowne wysyłanie okładki.
    static let streamArguments = ["stream", "--debounce=100"]

    let resources: MediaRemoteAdapterResources

    func startStream() throws -> any MediaRemoteAdapterSession {
        try ProcessSession(arguments: resources.arguments(Self.streamArguments))
    }

    func run(_ arguments: [String]) async -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: MediaRemoteAdapterResources.perlPath)
        process.arguments = resources.arguments(arguments)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return await withCheckedContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(returning: -1)
            }
        }
    }
}

/// Proces `perl … stream` z liniami stdout jako `AsyncStream`.
private final class ProcessSession: MediaRemoteAdapterSession, @unchecked Sendable {
    // `Process` nie jest Sendable; dostęp do niego chroni `lock`.
    private let process = Process()
    private let lock = NSLock()
    let lines: AsyncStream<String>

    init(arguments: [String]) throws {
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: MediaRemoteAdapterResources.perlPath)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        let (stream, continuation) = AsyncStream.makeStream(of: String.self, bufferingPolicy: .unbounded)
        lines = stream

        let splitter = LineSplitter()
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                // EOF: proces zamknął stdout (zakończył się albo padł).
                handle.readabilityHandler = nil
                if let rest = splitter.finish() { continuation.yield(rest) }
                continuation.finish()
                return
            }
            for line in splitter.append(chunk) { continuation.yield(line) }
        }

        do {
            try process.run()
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            continuation.finish()
            throw error
        }
    }

    deinit {
        terminate()
    }

    var terminationStatus: Int32? {
        lock.withLock { process.isRunning ? nil : process.terminationStatus }
    }

    func terminate() {
        lock.withLock {
            if process.isRunning { process.terminate() }
        }
    }
}

/// Dzieli strumień bajtów na linie. Wywoływany tylko z handlera jednego `FileHandle`,
/// który działa szeregowo; `lock` zabezpiecza na wypadek innego użycia.
final class LineSplitter: @unchecked Sendable {
    private var buffer = Data()
    private let lock = NSLock()

    func append(_ chunk: Data) -> [String] {
        lock.withLock {
            buffer.append(chunk)
            var lines: [String] = []
            while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let lineData = buffer[buffer.startIndex..<newline]
                if !lineData.isEmpty, let line = String(data: lineData, encoding: .utf8) {
                    lines.append(line)
                }
                buffer.removeSubrange(buffer.startIndex...newline)
            }
            return lines
        }
    }

    /// Reszta bez końcowego znaku nowej linii.
    func finish() -> String? {
        lock.withLock {
            defer { buffer.removeAll() }
            return buffer.isEmpty ? nil : String(data: buffer, encoding: .utf8)
        }
    }
}
