import Foundation
import Testing
@testable import TurntableCore

@Suite("Wall lyric style")
struct WallLyricStyleTests {
    private func decode(_ json: String) throws -> WallLyricStyle {
        try JSONDecoder().decode(WallLyricStyle.self, from: Data(json.utf8))
    }

    @Test func theDefaultIsTheOriginalLook() {
        let s = WallLyricStyle.default
        #expect(s.font == .classic)
        #expect(s.weight == .medium)
        #expect(s.italic)
        #expect(s.size == 1)
        #expect(s.colour == nil)
        #expect(s.opacity == 0.88)
        #expect(s.shadow == .none)
        #expect(s.alignment == .center)
    }

    @Test func roundTripsThroughJSON() throws {
        var s = WallLyricStyle()
        s.font = .family("Avenir Next")
        s.weight = .bold
        s.italic = false
        s.size = 1.4
        s.colour = .init(red: 0.2, green: 0.5, blue: 0.9)
        s.opacity = 0.6
        s.shadow = .glow
        s.shadowStrength = 0.8
        s.alignment = .trailing
        let data = try JSONEncoder().encode(s)
        #expect(try JSONDecoder().decode(WallLyricStyle.self, from: data) == s)
    }

    @Test func missingValuesComeFromTheDefault() throws {
        #expect(try decode("{}") == .default)
        let partial = try decode(#"{"size": 1.2, "shadow": "soft"}"#)
        #expect(partial.size == 1.2)
        #expect(partial.shadow == .soft)
        #expect(partial.font == .classic)
        #expect(partial.opacity == 0.88)
    }

    @Test func unknownChoicesFallBack() throws {
        let s = try decode(#"{"font": "comic", "weight": "ultra", "shadow": 3, "alignment": "justified", "italic": false}"#)
        #expect(s.font == .classic)
        #expect(s.weight == .medium)
        #expect(s.shadow == .none)
        #expect(s.alignment == .center)
        #expect(s.italic == false)   // what it does know is kept
        #expect(WallLyricStyle.Font(code: "family:") == .classic)
    }

    @Test func fontFamiliesWithOddNamesRoundTrip() {
        for name in ["Hoefler Text", "Font: With Colons", "Ünïcödé 字体", "  spaced  "] {
            let font = WallLyricStyle.Font.family(name)
            #expect(WallLyricStyle.Font(code: font.code) == font)
        }
        for font in WallLyricStyle.Font.builtIn {
            #expect(WallLyricStyle.Font(code: font.code) == font)
        }
    }

    @Test func valuesAreKeptInRange() throws {
        let s = try decode(#"{"size": 9, "opacity": 0.01, "shadowStrength": -2, "colour": {"red": 2, "green": -1, "blue": 0.5}}"#)
        #expect(s.size == 1.6)
        #expect(s.opacity == 0.3)
        #expect(s.shadowStrength == 0)
        #expect(s.colour == .init(red: 1, green: 0, blue: 0.5))
        var t = WallLyricStyle()
        t.size = .nan
        #expect(t.clamped.size == 1)
    }

    @Test func lyricsTimingStaysInRange() {
        #expect(LyricsTiming.clamp(0.04) == 0)
        #expect(LyricsTiming.clamp(-0.27) == -0.3)
        #expect(LyricsTiming.clamp(4) == 1.5)
        #expect(LyricsTiming.clamp(.infinity) == 0)
    }
}

@Suite("Lyrics while paused")
struct PausedLyricsTests {
    @Test func theDefaultKeepsShowingTheLine() {
        let p = PausedLyrics()
        #expect(p.mode == .keep)
        #expect(p.dimTo == 0.35)
        #expect(p.delay == 2)
        #expect(p.opacity(base: 0.88, playing: false) == 0.88)
    }

    @Test func roundTripsAndFillsIn() throws {
        let p = PausedLyrics(mode: .fadeOut, dimTo: 0.5, delay: 15)
        let data = try JSONEncoder().encode(p)
        #expect(try JSONDecoder().decode(PausedLyrics.self, from: data) == p)
        let partial = try JSONDecoder().decode(PausedLyrics.self, from: Data(#"{"mode": "dim", "dimTo": 5}"#.utf8))
        #expect(partial == PausedLyrics(mode: .dim, dimTo: 0.8, delay: 2))
        let unknown = try JSONDecoder().decode(PausedLyrics.self, from: Data(#"{"mode": "blur"}"#.utf8))
        #expect(unknown.mode == .keep)
    }

    @Test func opacityForEveryMode() {
        for mode in PausedLyrics.Mode.allCases {
            let p = PausedLyrics(mode: mode, dimTo: 0.5)
            #expect(p.opacity(base: 0.8, playing: true) == 0.8)   // playing: always as normal
            let paused = p.opacity(base: 0.8, playing: false)
            switch mode {
            case .keep, .showPaused: #expect(paused == 0.8)
            case .dim: #expect(abs(paused - 0.4) < 1e-9)
            case .fadeOut, .hide: #expect(paused == 0)
            }
        }
    }
}
