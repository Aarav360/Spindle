import Foundation
import Testing
@testable import TurntableCore

@Suite struct LyricsTests {
    let lrc = """
    [ar: Someone]
    [ti: A Song]
    [00:12.50] First line
    [00:15.00]
    [00:17.25][01:02.00] Chorus
    [00:20:50] Old-style stamp
    not a lyric line
    """

    @Test func parsesStampsAndSkipsTags() {
        let l = SyncedLyrics(lrc: lrc)
        #expect(l.lines.map(\.time) == [12.5, 15, 17.25, 20.5, 62])
        #expect(l.lines.map(\.text) == ["First line", "", "Chorus", "Old-style stamp", "Chorus"])
    }

    @Test func findsTheCurrentLine() {
        let l = SyncedLyrics(lrc: lrc)
        #expect(l.text(at: 0) == nil)
        #expect(l.text(at: 12.5) == "First line")
        #expect(l.text(at: 14.9) == "First line")
        #expect(l.text(at: 15.1) == "")
        #expect(l.text(at: 300) == "Chorus")
    }

    @Test func knowsWhenTheNextLineStarts() {
        let l = SyncedLyrics(lrc: lrc)
        #expect(l.nextChange(after: 0) == 12.5)
        #expect(l.nextChange(after: 12.5) == 15)
        #expect(l.nextChange(after: 61) == 62)
        #expect(l.nextChange(after: 62) == nil)
    }

    @Test func emptyInputHasNoLines() {
        #expect(SyncedLyrics(lrc: "").isEmpty)
        #expect(SyncedLyrics(lrc: "").index(at: 5) == nil)
    }
}

@Suite struct LRCLIBTests {
    @Test func exactMatchURL() {
        let url = LRCLIB.getURL(title: "Let It Happen", artist: "Tame Impala", album: "Currents", duration: 467.4)
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(url.path() == "/api/get")
        #expect(q.first { $0.name == "track_name" }?.value == "Let It Happen")
        #expect(q.first { $0.name == "artist_name" }?.value == "Tame Impala")
        #expect(q.first { $0.name == "album_name" }?.value == "Currents")
        #expect(q.first { $0.name == "duration" }?.value == "467")
    }

    @Test func leavesOutWhatIsUnknown() {
        let url = LRCLIB.getURL(title: "A & B", artist: "C", album: "", duration: nil)
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(q.map(\.name) == ["track_name", "artist_name"])
        #expect(q[0].value == "A & B")
    }

    @Test func cleansYouTubeTitles() {
        #expect(LRCLIB.cleanTitle("Song (Official Video)") == "Song")
        #expect(LRCLIB.cleanTitle("Song [Remastered 2011] (Lyric Video)") == "Song")
        #expect(LRCLIB.cleanTitle("Song (feat. Someone)") == "Song (feat. Someone)")
        #expect(LRCLIB.cleanTitle("Song (Live)") == "Song (Live)")
    }

    @Test func picksTheClosestSyncedResult() {
        let results = [
            LRCLIB.Record(syncedLyrics: nil, duration: 200),
            LRCLIB.Record(syncedLyrics: "[00:01.00] far", duration: 260),
            LRCLIB.Record(syncedLyrics: "[00:01.00] near", duration: 203),
            LRCLIB.Record(syncedLyrics: "[00:01.00] inst", instrumental: true, duration: 200),
        ]
        #expect(LRCLIB.pick(results, duration: 201)?.syncedLyrics == "[00:01.00] near")
        #expect(LRCLIB.pick(results, duration: 400) == nil)
        #expect(LRCLIB.pick(results, duration: nil)?.syncedLyrics == "[00:01.00] far")
    }
}
