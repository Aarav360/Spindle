import CoreGraphics
import Foundation
import Testing
@testable import TurntableCore

/// A repeatable random sequence, so a test sees the same pile every run.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite struct CardPileTests {
    let layout: SceneLayout

    init() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "App/Scenes/listening-room/scene.json")
        layout = try SceneLayout.load(from: url)
    }

    @Test func theCameraSeesTheCardWhereBlenderDrewIt() throws {
        let pile = try #require(layout.pile)
        let camera = SceneCamera(pile.camera, image: layout.size)
        let card = try #require(layout.card)
        let seen = pile.standPose.corners(size: pile.cardSize).map(camera.project)
        for (p, q) in zip(seen, card.corners.map(layout.pixel)) {
            #expect(abs(p.x - q.x) < 1 && abs(p.y - q.y) < 1, "\(p) vs \(q)")
        }
    }

    @Test func everyCardLandsInsideTheArea() throws {
        let pile = try #require(layout.pile)
        var rng = SeededRandom(state: 7)
        var cards = CardPile()
        for i in 0..<200 { cards.toss(title: "Song \(i)", artist: "", onto: pile, using: &rng) }
        for c in cards.cards {
            #expect(CardPile.fits(x: c.x, y: c.y, angle: c.angle, on: pile))
        }
    }

    @Test func cardsScatterRatherThanStacking() throws {
        let pile = try #require(layout.pile)
        var rng = SeededRandom(state: 3)
        var cards = CardPile()
        for i in 0..<20 { cards.toss(title: "Song \(i)", artist: "", onto: pile, using: &rng) }
        let xs = cards.cards.map(\.x), angles = cards.cards.map(\.angle)
        #expect(xs.max()! - xs.min()! > 0.04)
        #expect(angles.max()! - angles.min()! > 0.5)
        #expect(Set(cards.cards.map(\.id)).count == 20)
    }

    @Test func theBottomCardGoesOnceThePileIsFull() throws {
        let pile = try #require(layout.pile)
        var rng = SeededRandom(state: 1)
        var cards = CardPile()
        for i in 0..<(CardPile.limit + 3) { cards.toss(title: "Song \(i)", artist: "", onto: pile, using: &rng) }
        #expect(cards.cards.count == CardPile.limit)
        #expect(cards.cards.first?.title == "Song 3")
        #expect(cards.cards.last?.title == "Song \(CardPile.limit + 2)")
    }

    @Test func aPileIsSavedAndReadBack() throws {
        let pile = try #require(layout.pile)
        var rng = SeededRandom(state: 5)
        var cards = CardPile()
        cards.toss(title: "Night Drive", artist: "The Placeholders", onto: pile, using: &rng)
        var back = try JSONDecoder().decode(CardPile.self, from: JSONEncoder().encode(cards))
        #expect(back == cards)
        back.toss(title: "Paper Moon", artist: "", onto: pile, using: &rng)
        #expect(back.cards.map(\.id) == [1, 2])   // ids carry on from where they were
    }
}
