import Foundation
import Testing
@testable import NotchIsland

/// Fixture'y w formacie `mediaremote-adapter.pl stream` (skrócone wyjście z macOS 26).
@Suite("MediaRemoteAdapterParser")
struct MediaRemoteAdapterParserTests {
    private static let fullSpotify = """
    {"type":"data","diff":false,"payload":{"album":"Album","mediaType":"kMRMediaRemoteNowPlayingInfoTypeAudio",\
    "elapsedTime":102.448,"timestamp":"2026-12-03T15:53:51Z","supportedCommands":[{"id":2,"name":"TogglePlayPause","enabled":true}],\
    "bundleIdentifier":"com.spotify.client","processIdentifier":777,"title":"Utwór","duration":190.352,\
    "artist":"Wykonawca","playing":false}}
    """

    @Test func parsesFullPayload() throws {
        var parser = MediaRemoteAdapterParser()
        let track = try #require(try parser.consume(line: Self.fullSpotify))
        #expect(track.bundleIdentifier == "com.spotify.client")
        #expect(track.source == .spotify)
        #expect(track.title == "Utwór")
        #expect(track.artist == "Wykonawca")
        #expect(track.album == "Album")
        #expect(track.duration == 190.352)
        #expect(track.position == 102.448)
        #expect(track.state == .paused)
        #expect(track.artwork == nil)
    }

    @Test func appliesDiffsAndRemovesNullKeys() throws {
        var parser = MediaRemoteAdapterParser()
        _ = try parser.consume(line: Self.fullSpotify)

        let diff = #"{"type":"data","diff":true,"payload":{"title":"Następny","album":null,"elapsedTime":0}}"#
        let track = try #require(try parser.consume(line: diff))
        #expect(track.title == "Następny")
        #expect(track.album == "")
        #expect(track.artist == "Wykonawca")
        #expect(track.position == 0)
    }

    @Test func emptyPayloadMeansNothingIsPlaying() throws {
        var parser = MediaRemoteAdapterParser()
        _ = try parser.consume(line: Self.fullSpotify)
        let track = try parser.consume(line: #"{"type":"data","diff":false,"payload":{}}"#)
        #expect(track == nil)
    }

    @Test func prefersParentApplicationForBrowsers() throws {
        var parser = MediaRemoteAdapterParser()
        let line = """
        {"type":"data","diff":false,"payload":{"title":"Film","bundleIdentifier":"com.apple.WebKit.GPU",\
        "parentApplicationBundleIdentifier":"com.apple.Safari","playing":false}}
        """
        let track = try #require(try parser.consume(line: line))
        #expect(track.bundleIdentifier == "com.apple.Safari")
        #expect(track.source == nil)
    }

    @Test func decodesBase64Artwork() throws {
        let bytes = Data([0x89, 0x50, 0x4E, 0x47])
        var parser = MediaRemoteAdapterParser()
        let line = """
        {"type":"data","diff":false,"payload":{"title":"T","bundleIdentifier":"com.apple.Music","playing":false,\
        "artworkData":"\(bytes.base64EncodedString())","artworkMimeType":"image/png"}}
        """
        let track = try #require(try parser.consume(line: line))
        #expect(track.artwork == .data(bytes))
    }

    @Test func extrapolatesPositionWhilePlaying() throws {
        let stamp = Date.now.addingTimeInterval(-10).formatted(.iso8601)
        var parser = MediaRemoteAdapterParser()
        let line = """
        {"type":"data","diff":false,"payload":{"title":"T","bundleIdentifier":"com.spotify.client","playing":true,\
        "elapsedTime":5,"duration":100,"timestamp":"\(stamp)","playbackRate":1}}
        """
        let track = try #require(try parser.consume(line: line))
        #expect(track.state == .playing)
        #expect(abs(track.position - 15) < 1.5)
    }

    @Test func positionNeverExceedsDuration() throws {
        let stamp = Date.now.addingTimeInterval(-600).formatted(.iso8601)
        var parser = MediaRemoteAdapterParser()
        let line = """
        {"type":"data","diff":false,"payload":{"title":"T","bundleIdentifier":"x","playing":true,\
        "elapsedTime":5,"duration":100,"timestamp":"\(stamp)"}}
        """
        #expect(try parser.consume(line: line)?.position == 100)
    }

    @Test func missingTitleIsNotATrack() throws {
        var parser = MediaRemoteAdapterParser()
        let line = #"{"type":"data","diff":false,"payload":{"title":"  ","bundleIdentifier":"x","playing":true}}"#
        #expect(try parser.consume(line: line) == nil)
    }

    @Test func rejectsMalformedLines() {
        var parser = MediaRemoteAdapterParser()
        #expect(throws: MediaRemoteAdapterParser.ParseError.invalidJSON) { try parser.consume(line: "Failed to load") }
        #expect(throws: MediaRemoteAdapterParser.ParseError.unexpectedType("error")) {
            try parser.consume(line: #"{"type":"error","payload":{}}"#)
        }
    }

    @Test func splitsChunksIntoLines() {
        let splitter = LineSplitter()
        #expect(splitter.append(Data("{\"a\":1}\n{\"b\"".utf8)) == [#"{"a":1}"#])
        #expect(splitter.append(Data(":2}\n\n".utf8)) == [#"{"b":2}"#])
        #expect(splitter.append(Data("tail".utf8)).isEmpty)
        #expect(splitter.finish() == "tail")
        #expect(splitter.finish() == nil)
    }
}
