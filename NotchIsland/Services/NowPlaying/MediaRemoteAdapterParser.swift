import Foundation

/// Składa stan „now playing” z linii JSON wypisywanych przez `mediaremote-adapter.pl stream`.
///
/// Format linii: `{"type":"data","diff":Bool,"payload":{…}}`. Pełny payload (`diff: false`)
/// zastępuje stan, diff go aktualizuje, a klucz z wartością `null` znika ze stanu.
/// Pusty stan oznacza, że nic nie odtwarza.
struct MediaRemoteAdapterParser {
    enum ParseError: Error, Equatable {
        case invalidJSON
        case unexpectedType(String?)
    }

    private var payload: [String: Any] = [:]

    /// Przetwarza jedną linię i zwraca aktualny utwór (`nil` = nic nie gra).
    mutating func consume(line: String) throws -> NowPlayingTrack? {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let message = object as? [String: Any] else {
            throw ParseError.invalidJSON
        }
        let type = message["type"] as? String
        guard type == "data", let update = message["payload"] as? [String: Any] else {
            throw ParseError.unexpectedType(type)
        }

        if message["diff"] as? Bool ?? false {
            for (key, value) in update {
                if value is NSNull {
                    payload[key] = nil
                } else {
                    payload[key] = value
                }
            }
        } else {
            payload = update.filter { !($0.value is NSNull) }
        }
        return Self.track(from: payload)
    }

    static func track(from payload: [String: Any]) -> NowPlayingTrack? {
        guard let title = payload["title"] as? String,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let bundleIdentifier = (payload["parentApplicationBundleIdentifier"] as? String)
                ?? (payload["bundleIdentifier"] as? String) else {
            return nil
        }

        let duration = max(0, number(payload["duration"]) ?? 0)
        var position = max(0, number(payload["elapsedTime"]) ?? 0)
        let isPlaying = payload["playing"] as? Bool ?? false

        // `elapsedTime` to pozycja w chwili `timestamp`; przy odtwarzaniu doliczamy, ile minęło.
        if isPlaying,
           let stamp = payload["timestamp"] as? String,
           let date = try? Date(stamp, strategy: .iso8601) {
            let rate = number(payload["playbackRate"]) ?? 1
            position += max(0, Date.now.timeIntervalSince(date)) * rate
        }
        if duration > 0 { position = min(position, duration) }

        var artwork: NowPlayingArtwork?
        if let encoded = payload["artworkData"] as? String,
           let data = Data(base64Encoded: encoded), !data.isEmpty {
            artwork = .data(data)
        }

        return NowPlayingTrack(
            bundleIdentifier: bundleIdentifier,
            title: title,
            artist: payload["artist"] as? String ?? "",
            album: payload["album"] as? String ?? "",
            duration: duration,
            position: position,
            state: isPlaying ? .playing : .paused,
            artwork: artwork
        )
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }
}
