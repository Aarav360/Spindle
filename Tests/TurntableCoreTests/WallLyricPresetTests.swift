import Foundation
import Testing
@testable import TurntableCore

@Suite struct WallLyricPresetTests {
    @Test func theFirstPresetIsTheDefaultLook() {
        #expect(WallLyricPreset.all.first?.style == .default)
        #expect(WallLyricPreset.matching(.default)?.id == "classic")
    }

    @Test func presetsAreDistinct() {
        let all = WallLyricPreset.all
        #expect(all.count >= 3 && all.count <= 5)
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(Set(all.map(\.name)).count == all.count)
        for (i, a) in all.enumerated() {
            for b in all[(i + 1)...] { #expect(a.style != b.style, "\(a.id) and \(b.id) look the same") }
        }
    }

    @Test func presetStylesAreWithinRange() {
        for p in WallLyricPreset.all { #expect(p.style == p.style.clamped, "\(p.id) is out of range") }
    }

    /// Saved and read back, a preset's style still matches it, so the picker shows it chosen.
    @Test func presetsSurviveSaving() throws {
        for p in WallLyricPreset.all {
            let data = try JSONEncoder().encode(p.style)
            let back = try JSONDecoder().decode(WallLyricStyle.self, from: data)
            #expect(WallLyricPreset.matching(back)?.id == p.id)
        }
    }

    @Test func aChangedStyleMatchesNoPreset() {
        var s = WallLyricPreset.neon.style
        s.size += 0.05
        #expect(WallLyricPreset.matching(s) == nil)
    }

    /// Between them, the presets use every kind of setting.
    @Test func presetsShowOffEverySetting() {
        let styles = WallLyricPreset.all.map(\.style)
        #expect(Set(styles.map(\.font.code)).count >= 4)
        #expect(Set(styles.map(\.weight)).count >= 3)
        #expect(Set(styles.map(\.italic)) == [true, false])
        #expect(Set(styles.map(\.shadow)) == Set(WallLyricStyle.Shadow.allCases))
        #expect(Set(styles.map(\.alignment)) == Set(WallLyricStyle.Alignment.allCases))
        #expect(styles.contains { $0.colour == nil } && styles.contains { $0.colour != nil })
        #expect(Set(styles.map(\.size)).count >= 4)
        #expect(Set(styles.map(\.opacity)).count >= 4)
    }
}
