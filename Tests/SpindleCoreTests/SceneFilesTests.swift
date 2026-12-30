import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import SpindleCore

/// Checks on every exported scene in `App/Scenes`.
@Suite struct SceneFilesTests {
    static let scenes = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "App/Scenes")

    static func layout(_ name: String) throws -> SceneLayout {
        try SceneLayout.load(from: scenes.appending(path: "\(name)/scene.json"))
    }

    @Test(arguments: ["listening-room", "late-night", "close-up", "night-train", "greenhouse", "turntable-only"])
    func everyPictureIsThere(name: String) throws {
        let layout = try Self.layout(name)
        var files = [layout.plate] + layout.sleeves.map(\.mask) + layout.arm.frames.map(\.file) + layout.placeholderCovers.values
        files += [layout.card?.mask, layout.pile?.light].compactMap { $0 }
        if let s = layout.scenery { files += [s.mask, s.still] + s.strips.map(\.image) }
        if let c = layout.curtains { files += c.frames + [c.closed] }
        if let d = layout.day { files += d.layers.values.map(\.file) + d.arm + [d.pileLight] + [d.hours].compactMap { $0 } }
        for f in files {
            let url = Self.scenes.appending(path: "\(name)/\(f)").standardizedFileURL
            #expect(FileManager.default.fileExists(atPath: url.path), "\(name) is missing \(f)")
        }
    }

    @Test(arguments: ["listening-room", "late-night", "night-train", "greenhouse"])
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

    @Test func theGreenhouseHasPlantLabels() throws {
        let greenhouse = try Self.layout("greenhouse")
        #expect(greenhouse.cardStyle == .plant)
        let outline = try #require(greenhouse.cardOutline)
        #expect(outline.allSatisfy { $0.count == 2 && $0.allSatisfy { (0...1).contains($0) } })
        // The stake: narrow at the bottom, below the plate.
        let low = outline.filter { $0[1] < 0.29 }.map { $0[0] }
        #expect(low.count >= 3 && low.allSatisfy { (0.4...0.6).contains($0) })
    }

    @Test(arguments: ["night-train", "greenhouse"])
    func cutOutCardsLandOnTheTable(name: String) throws {
        let pile = try #require(try Self.layout(name).pile)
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
        for name in ["listening-room", "late-night", "close-up", "greenhouse", "turntable-only"] {
            #expect(try Self.layout(name).curtains == nil)
        }
    }

    @Test func theRoomsHaveNoMovingView() throws {
        for name in ["listening-room", "late-night", "close-up", "greenhouse", "turntable-only"] {
            #expect(try Self.layout(name).scenery == nil)
        }
    }

    @Test func onlyTheGreenhouseHasAMovingDay() throws {
        let layout = try Self.layout("greenhouse")
        let day = try #require(layout.day)
        #expect(Set(day.layers.keys) == ["lamps", "left", "right", "dome", "window"])
        #expect(day.arm.count == layout.arm.frames.count)
        #expect(day.hours != nil)
        for layer in day.layers.values {   // compressed for the graphics chip, the size of the plate
            let head = [UInt8](try Data(contentsOf: Self.scenes.appending(path: "greenhouse/\(layer.file)")).prefix(16))
            #expect(Array(head.prefix(4)) == [0x13, 0xAB, 0xA1, 0x5C])
            #expect(Int(head[7]) | Int(head[8]) << 8 == layout.image[0] && Int(head[10]) | Int(head[11]) << 8 == layout.image[1])
        }
        // Old cards and lyrics go from night to day and back.
        #expect(DayLight(hour: 0).daylight(on: day.table) == 0 && DayLight(hour: 12).daylight(on: day.table) == 1)
        #expect(DayLight(hour: 0).brightness(of: day.wall) < 0.54 && DayLight(hour: 12).brightness(of: day.wall) > 0.54)
        for name in ["listening-room", "late-night", "close-up", "night-train", "turntable-only"] {
            #expect(try Self.layout(name).day == nil)
        }
    }

    /// The app only uses a mask's transparency; one that still has its colour takes four times
    /// the memory. scripts/pack-scene.py strips it.
    @Test(arguments: ["listening-room", "late-night", "close-up", "night-train", "greenhouse", "turntable-only"])
    func masksHoldOnlyTransparency(name: String) throws {
        let layout = try Self.layout(name)
        let masks = layout.sleeves.map(\.mask) + [layout.card?.mask, layout.scenery?.mask].compactMap { $0 }
        for f in masks {
            let png = try Data(contentsOf: Self.scenes.appending(path: "\(name)/\(f)"))
            // In a PNG's header, byte 24 is the bits per sample and byte 25 the kind: 0 is one channel.
            #expect(png.count > 26 && png[24] == 8 && png[25] == 0, "\(name)/\(f) still has colour: run scripts/pack-scene.py")
        }
    }

    /// Blender writes a colour even where a picture is fully see-through. It is never drawn, but
    /// it is a third of a tonearm frame's weight; scripts/pack-scene.py clears it.
    @Test(arguments: ["listening-room", "late-night", "close-up", "night-train", "greenhouse"])
    func tonearmFramesHideNoColour(name: String) throws {
        let layout = try Self.layout(name)
        let frames = layout.arm.frames.map(\.file) + (layout.day?.arm ?? [])
        for f in stride(from: 0, to: frames.count, by: 37).map({ frames[$0] }) {
            let url = Self.scenes.appending(path: "\(name)/\(f)")
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            try #require(image.bitsPerPixel == 32 && image.alphaInfo == .last, "\(name)/\(f) isn't plain RGBA")
            let data = try #require(image.dataProvider?.data as Data?)
            var hidden = 0
            for y in 0..<image.height {
                let row = y * image.bytesPerRow
                for x in 0..<image.width where data[row + x * 4 + 3] == 0 {
                    if data[row + x * 4] != 0 || data[row + x * 4 + 1] != 0 || data[row + x * 4 + 2] != 0 { hidden += 1 }
                }
            }
            #expect(hidden == 0, "\(name)/\(f) has colour under \(hidden) see-through pixels: run scripts/pack-scene.py")
        }
    }

    /// One set of stand-in covers, not a copy in every scene.
    @Test(arguments: ["listening-room", "late-night", "close-up", "night-train", "greenhouse", "turntable-only"])
    func standInCoversAreShared(name: String) throws {
        for f in try Self.layout(name).placeholderCovers.values {
            #expect(f.hasPrefix("../shared/covers/"), "\(name) has its own \(f): run scripts/pack-scene.py")
        }
    }
}
