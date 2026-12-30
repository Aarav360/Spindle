import CoreGraphics
import Foundation
import Testing
@testable import SpindleCore

/// Checks on every exported scene in `App/Scenes`.
@Suite struct SceneFilesTests {
    static let scenes = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "App/Scenes")

    static func layout(_ name: String) throws -> SceneLayout {
        try SceneLayout.load(from: scenes.appending(path: "\(name)/scene.json"))
    }

    @Test(arguments: ["listening-room", "late-night", "close-up", "night-train", "turntable-only"])
    func everyPictureIsThere(name: String) throws {
        let layout = try Self.layout(name)
        var files = [layout.plate] + layout.sleeves.map(\.mask) + layout.arm.frames.map(\.file) + layout.placeholderCovers.values
        files += [layout.card?.mask, layout.pile?.light].compactMap { $0 }
        if let s = layout.scenery { files += [s.mask, s.still] + s.strips.map(\.image) }
        if let c = layout.curtains { files += c.frames + [c.closed] }
        for f in files {
            let url = Self.scenes.appending(path: "\(name)/\(f)").standardizedFileURL
            #expect(FileManager.default.fileExists(atPath: url.path), "\(name) is missing \(f)")
        }
    }

    @Test(arguments: ["listening-room", "late-night", "night-train"])
    func theCameraSeesTheCardWhereBlenderDrewIt(name: String) throws {
        let layout = try Self.layout(name)
        let pile = try #require(layout.pile), card = try #require(layout.card)
        let camera = SceneCamera(pile.camera, image: layout.size)
        let seen = pile.standPose.corners(size: pile.cardSize).map(camera.project)
        for (p, q) in zip(seen, card.corners.map(layout.pixel)) {
            #expect(abs(p.x - q.x) < 1 && abs(p.y - q.y) < 1, "\(p) vs \(q)")
        }
    }

    @Test func theTrainHasTicketsAndTheRoomPlainCards() throws {
        let train = try Self.layout("night-train")
        #expect(train.cardStyle == .ticket)
        let outline = try #require(train.cardOutline)
        #expect(outline.count > 4)
        #expect(outline.allSatisfy { $0.count == 2 && $0.allSatisfy { (0...1).contains($0) } })
        let room = try Self.layout("listening-room")
        #expect(room.cardStyle == nil && room.cardOutline == nil)
    }

    @Test func ticketsLandOnTheTable() throws {
        let pile = try #require(try Self.layout("night-train").pile)
        var rng = SeededRandom(state: 5)
        var cards = CardPile()
        for i in 0..<200 { cards.toss(title: "Song \(i)", artist: "", onto: pile, using: &rng) }
        #expect(cards.cards.allSatisfy { CardPile.fits(x: $0.x, y: $0.y, angle: $0.angle, on: pile) })
    }

    @Test func theTrainsViewTakesHoursToRepeat() throws {
        let scenery = try #require(try Self.layout("night-train").scenery)
        // Laid end to end with a copy of itself, a strip must always cover the window, even
        // when speeding up carries it a little past its own length.
        for s in scenery.strips { #expect(s.width - s.speed * 2.5 > scenery.size[0], "\(s.image) is too short") }
        // Nearer strips go by faster.
        #expect(zip(scenery.strips, scenery.strips.dropFirst()).allSatisfy { $0.speed < $1.speed })
        // How long until every strip is back within a pixel or so of where it began, all at once.
        let loops = scenery.strips.map { $0.width / $0.speed }
        let slowest = try #require(loops.max())
        for k in 1...30 {   // the slowest strip's loop, over and over: about 6 hours
            let t = Double(k) * slowest
            let off = zip(scenery.strips, loops).map { s, loop in
                abs(t / loop - (t / loop).rounded()) * s.width
            }
            #expect(off.contains { $0 > 100 }, "the view repeats after \(Int(t)) s")
        }
    }

    @Test func onlyTheTrainHasCurtains() throws {
        let train = try Self.layout("night-train")
        let curtains = try #require(train.curtains)
        #expect(curtains.frames.count > 60)
        // They cover the whole window, inside the picture.
        let r = train.pixelRect(curtains.rect)
        #expect(CGRect(origin: .zero, size: train.size).contains(r))
        #expect(r.contains(train.pixelRect(try #require(train.scenery).maskRect)))
        for name in ["listening-room", "late-night", "close-up", "turntable-only"] {
            #expect(try Self.layout(name).curtains == nil)
        }
    }

    @Test func theRoomsHaveNoMovingView() throws {
        for name in ["listening-room", "late-night", "close-up", "turntable-only"] {
            #expect(try Self.layout(name).scenery == nil)
        }
    }

    /// The app only uses a mask's transparency; one that still has its colour takes four times
    /// the memory. scripts/pack-scene.py strips it.
    @Test(arguments: ["listening-room", "late-night", "close-up", "night-train", "turntable-only"])
    func masksHoldOnlyTransparency(name: String) throws {
        let layout = try Self.layout(name)
        let masks = layout.sleeves.map(\.mask) + [layout.card?.mask, layout.scenery?.mask].compactMap { $0 }
        for f in masks {
            let png = try Data(contentsOf: Self.scenes.appending(path: "\(name)/\(f)"))
            // In a PNG's header, byte 24 is the bits per sample and byte 25 the kind: 0 is one channel.
            #expect(png.count > 26 && png[24] == 8 && png[25] == 0, "\(name)/\(f) still has colour: run scripts/pack-scene.py")
        }
    }

    /// One set of stand-in covers, not a copy in every scene.
    @Test(arguments: ["listening-room", "late-night", "close-up", "night-train", "turntable-only"])
    func standInCoversAreShared(name: String) throws {
        for f in try Self.layout(name).placeholderCovers.values {
            #expect(f.hasPrefix("../shared/covers/"), "\(name) has its own \(f): run scripts/pack-scene.py")
        }
    }
}
