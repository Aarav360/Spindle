import Foundation
import Testing
@testable import TurntableCore

@Suite("Parsing Kaset's player info")
struct PlayerInfoParserTests {
    static let playing = """
    {"isPlaying":true,"isPaused":false,"position":45.2,"duration":180,"volume":75,
     "shuffling":false,"repeating":"off","muted":false,"likeStatus":"none","isAd":false,
     "currentTrack":{"name":"So What","artist":"Miles Davis","album":"Kind of Blue","duration":562,
       "videoId":"abc123","artworkURL":"https://lh3.googleusercontent.com/xyz=w60-h60-l90-rj"}}
    """

    @Test func playingSong() throws {
        let np = try #require(try PlayerInfoParser.parse(Self.playing))
        #expect(np.track.title == "So What")
        #expect(np.track.artist == "Miles Davis")
        #expect(np.track.album == "Kind of Blue")
        #expect(np.track.id == "abc123")
        #expect(np.state == .playing)
        #expect(np.isAd == false)
        #expect(np.position == 45.2)
        #expect(np.track.artworkURL?.absoluteString == "https://lh3.googleusercontent.com/xyz=w600-h600-l90-rj")
    }

    @Test func pausedSong() throws {
        let json = Self.playing.replacingOccurrences(of: #""isPlaying":true,"isPaused":false"#, with: #""isPlaying":false,"isPaused":true"#)
        #expect(try PlayerInfoParser.parse(json)?.state == .paused)
    }

    @Test func bufferingShowsAsPaused() throws {
        let json = Self.playing.replacingOccurrences(of: #""isPlaying":true"#, with: #""isPlaying":false"#)
        #expect(try PlayerInfoParser.parse(json)?.state == .paused)
    }

    @Test func adKeepsInterruptedSongAndDropsPosition() throws {
        let json = Self.playing.replacingOccurrences(of: #""isAd":false"#, with: #""isAd":true"#)
        let np = try #require(try PlayerInfoParser.parse(json))
        #expect(np.isAd)
        #expect(np.track.title == "So What")
        #expect(np.position == nil)
        #expect(np.duration == nil)
    }

    @Test func nothingLoaded() throws {
        #expect(try PlayerInfoParser.parse(#"{"isPlaying":false,"isPaused":false,"isAd":false}"#) == nil)
        #expect(try PlayerInfoParser.parse("{}") == nil)
    }

    @Test func youTubeOnlyModeUsesTheVideo() throws {
        let json = #"{"video":{"isPlaying":true,"isAd":false,"position":10,"duration":100,"videoId":"vid1","title":"A video","channel":"A channel"}}"#
        let np = try #require(try PlayerInfoParser.parse(json))
        #expect(np.track.title == "A video")
        #expect(np.track.artist == "A channel")
        #expect(np.track.artworkURL?.absoluteString == "https://i.ytimg.com/vi/vid1/hqdefault.jpg")
        #expect(np.state == .playing)
    }

    @Test func playingVideoWinsOverPausedSong() throws {
        let json = Self.playing
            .replacingOccurrences(of: #""isPlaying":true,"isPaused":false"#, with: #""isPlaying":false,"isPaused":true"#)
            .replacingOccurrences(of: #""isAd":false,"#, with: #""isAd":false,"video":{"isPlaying":true,"videoId":"v","title":"Clip","channel":"C"},"#)
        #expect(try PlayerInfoParser.parse(json)?.track.title == "Clip")
    }

    @Test func pausedVideoLosesToSong() throws {
        let json = Self.playing
            .replacingOccurrences(of: #""isAd":false,"#, with: #""isAd":false,"video":{"isPlaying":false,"videoId":"v","title":"Clip","channel":"C"},"#)
        #expect(try PlayerInfoParser.parse(json)?.track.title == "So What")
    }

    @Test func invalidJSONThrows() {
        #expect(throws: PlayerInfoParser.InvalidJSON.self) { try PlayerInfoParser.parse("Player not available") }
    }

    @Test func artworkURLWithoutSizeIsLeftAlone() {
        let url = URL(string: "https://i.ytimg.com/vi/x/sddefault.jpg")!
        #expect(ArtworkURL.sized(url, pixels: 600) == url)
    }

    @Test func fourCharCode() {
        #expect(KasetBridge.fourCharCode("Kast") == 0x4B61_7374)
    }

    @Test func errorCodes() {
        #expect(PlayerError(code: -600) == .notRunning)
        #expect(PlayerError(code: -1743) == .notPermitted)
        #expect(PlayerError(code: -1712) == .timedOut)
        #expect(PlayerError(code: -10000) == .appleEvent(-10000))
    }
}
