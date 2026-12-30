import AppKit
import ImageIO
import SpindleCore

/// A rendered scene from `App/Scenes/<name>/`: the background plate, tonearm frames,
/// sleeve masks, placeholder covers and the layout that says where they all go.
@MainActor
final class SceneAssets {
    let base: URL
    let layout: SceneLayout
    let plan: ArmPlan
    let plate: CGImage
    /// In the same order as `layout.sleeves`.
    let masks: [CGImage?]
    let placeholders: [String: CGImage]
    let cardMask: CGImage?
    /// How much the wall's light dims lyrics painted on it, 0 to 1 (1: full strength).
    let wallLight: CGFloat
    /// How card stock lying where the card pile goes is lit; `nil` if the scene has no pile.
    let pileLight: PixelMap?

    /// Where the stand-in covers are, by sleeve name. Scenes share one set (`../shared/covers`).
    var placeholderURLs: [String: URL] {
        layout.placeholderCovers.mapValues { base.appending(path: $0).standardizedFileURL }
    }

    private var armCache: [Int: CGImage] = [:]
    private var dayArmCache: [Int: CGImage] = [:]

    /// The pictures a moving day is made of, shared by every display and let go with the last one.
    private weak var sharedDayRoom: DayRoom?
    /// Where the day has got to, so it carries on when the windows are made again.
    var daySecond: Double?
    func dayRoom() -> DayRoom? {
        if let room = sharedDayRoom { return room }
        guard let day = layout.day else { return nil }
        let room = DayRoom(day, base: base)
        sharedDayRoom = room
        return room
    }

    /// How card stock lying where the card pile goes is lit at noon, for scenes with a moving day.
    private(set) lazy var dayPileLight: PixelMap? = layout.day
        .flatMap { Self.image(base.appending(path: $0.pileLight), cache: false) }.flatMap { PixelMap($0) }

    private init(base: URL, layout: SceneLayout, plate: CGImage) {
        self.base = base
        self.layout = layout
        self.plate = plate
        plan = ArmPlan(layout.arm)
        masks = layout.sleeves.map { Self.mask(base.appending(path: $0.mask)) }
        placeholders = layout.placeholderCovers.compactMapValues { Self.image(base.appending(path: $0)) }
        cardMask = layout.card.flatMap { Self.mask(base.appending(path: $0.mask)) }
        let light = Self.wallBrightness(base.appending(path: layout.plate), layout: layout)
        wallLight = Self.wallLight(brightness: light)
        pileLight = layout.pile.flatMap { Self.image(base.appending(path: $0.light)) }.flatMap { PixelMap($0) }
    }

    /// The card in the stand as the render shows it, and where that crop starts in the
    /// image (pixels, origin top left). Read from a copy of the plate that is let go at once,
    /// so the plate itself stays undecoded until Core Animation draws it.
    private(set) lazy var standCard: (map: PixelMap, origin: CGPoint)? = {
        guard let card = layout.card,
              let plate = Self.image(base.appending(path: layout.plate), decodeNow: false, cache: false) else { return nil }
        let r = card.maskRect
        let crop = CGRect(x: r[0] - 2, y: r[1] - 2, width: r[2] + 4, height: r[3] + 4)
        return PixelMap(plate, crop: crop).map { ($0, crop.origin) }
    }()

    /// Lyrics are dimmed less on a bright wall than a dark one.
    private static func wallLight(brightness: CGFloat) -> CGFloat { min(1, 0.30 + 2.4 * brightness) }

    /// For the lyric preview in Settings: the part of scene `name`'s picture around the wall,
    /// where the wall's corners fall in it, and its light. `nil` if the scene has no wall.
    static func wallPreview(named name: String) -> WallPreview? {
        for base in folders(named: name) {
            guard let data = try? Data(contentsOf: base.appending(path: "scene.json")),
                  let layout = try? JSONDecoder().decode(SceneLayout.self, from: data) else { continue }
            guard let wall = layout.wall else { return nil }
            let url = base.appending(path: layout.plate)
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let picture = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary) else { return nil }
            // The wall with some room around it, as a wide strip (corners are 0-1, origin top left).
            let xs = wall.map { $0[0] }, ys = wall.map { $0[1] }
            let w = xs.max()! - xs.min()!, h = ys.max()! - ys.min()!
            let aspect = Double(picture.width) / Double(picture.height), strip = 3.4   // the strip's width to height
            let cw = min(1, max(w * 1.3, h * 1.2 * strip / aspect)), ch = min(1, cw * aspect / strip)
            let cx = min(max((xs.min()! + xs.max()!) / 2 - cw / 2, 0), 1 - cw)
            let cy = min(max((ys.min()! + ys.max()!) / 2 - ch / 2, 0), 1 - ch)
            let crop = CGRect(x: cx * Double(picture.width), y: cy * Double(picture.height),
                              width: cw * Double(picture.width), height: ch * Double(picture.height)).integral
            guard let image = picture.cropping(to: crop) else { return nil }
            let corners = wall.map { CGPoint(x: ($0[0] - cx) / cw, y: ($0[1] - cy) / ch) }
            return WallPreview(image: image, corners: corners,
                               light: wallLight(brightness: wallBrightness(url, layout: layout)))
        }
        return nil
    }

    /// How bright the wall is where lyrics go, 0 to 1, from a small thumbnail of the plate.
    private static func wallBrightness(_ url: URL, layout: SceneLayout) -> CGFloat {
        guard let wall = layout.wall, let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 96] as CFDictionary) else { return 0.3 }
        let w = thumb.width, h = thumb.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0.3 }
        ctx.draw(thumb, in: CGRect(x: 0, y: 0, width: w, height: h))
        let xs = wall.map { $0[0] }, ys = wall.map { $0[1] }   // 0-1, origin top left (rows run top down here too)
        var sum = 0.0, n = 0.0
        for y in Int(ys.min()! * Double(h))..<max(Int(ys.max()! * Double(h)), 1) {
            for x in Int(xs.min()! * Double(w))..<max(Int(xs.max()! * Double(w)), 1) where x < w && y < h && x >= 0 && y >= 0 {
                let i = (y * w + x) * 4
                sum += (0.2126 * Double(px[i]) + 0.7152 * Double(px[i + 1]) + 0.0722 * Double(px[i + 2])) / 255
                n += 1
            }
        }
        return n > 0 ? CGFloat(sum / n) : 0.3
    }

    /// Looks in the app bundle, then (for `swift run` during development) next to the sources.
    /// Where scene `name` may be, in order of preference.
    static func folders(named name: String) -> [URL] {
        var candidates: [URL] = []
        // For development: SPINDLE_SCENE_DIR points straight at an exported scene folder.
        if let dir = ProcessInfo.processInfo.environment["SPINDLE_SCENE_DIR"] { candidates.append(URL(fileURLWithPath: dir)) }
        if let res = Bundle.main.resourceURL { candidates.append(res.appending(path: "Scenes/\(name)")) }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        candidates.append(repo.appending(path: "App/Scenes/\(name)"))
        return candidates
    }

    /// A small picture of scene `name` for the settings window, or `nil` if it isn't there.
    static func thumbnail(named name: String, maxPixels: Int = 360) -> CGImage? {
        for base in folders(named: name) {
            guard let data = try? Data(contentsOf: base.appending(path: "scene.json")),
                  let layout = try? JSONDecoder().decode(SceneLayout.self, from: data),
                  let src = CGImageSourceCreateWithURL(base.appending(path: layout.plate) as CFURL, nil) else { continue }
            return CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels] as CFDictionary)
        }
        return nil
    }

    static func load(named name: String = "listening-room") -> SceneAssets? {
        for base in folders(named: name) {
            let json = base.appending(path: "scene.json")
            guard FileManager.default.fileExists(atPath: json.path) else { continue }
            do {
                let layout = try SceneLayout.load(from: json)
                // The plate is decoded by Core Animation when it is first drawn, not here,
                // so only one full-size copy of it exists.
                guard let plate = image(base.appending(path: layout.plate), decodeNow: false) else {
                    log.error("scene \(name, privacy: .public): can't read \(layout.plate, privacy: .public)")
                    return nil
                }
                return SceneAssets(base: base, layout: layout, plate: plate)
            } catch {
                log.error("scene \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                return nil
            }
        }
        log.error("scene \(name, privacy: .public) not found")
        return nil
    }

    /// The tonearm frame at `index`. Keeps the last few, which covers a swing in either direction.
    /// `daylight` runs from the scene's own light (0) to noon (1), for scenes with a moving day.
    func armFrame(_ index: Int, daylight: Double = 0) -> CGImage? {
        guard daylight > 0, let day = layout.day, day.arm.indices.contains(index) else {
            if !dayArmCache.isEmpty { dayArmCache = [:] }   // by night the noon frames aren't needed
            return armFrame(index, layout.arm.frames.map(\.file), &armCache)
        }
        let noon = armFrame(index, day.arm, &dayArmCache)
        guard daylight < 1 else {
            if !armCache.isEmpty { armCache = [:] }   // nor the scene's own at noon
            return noon
        }
        return Self.blend(armFrame(index, layout.arm.frames.map(\.file), &armCache), noon, daylight)
    }

    private func armFrame(_ index: Int, _ files: [String], _ cache: inout [Int: CGImage]) -> CGImage? {
        guard files.indices.contains(index) else { return nil }
        if let hit = cache[index] { return hit }
        guard let img = Self.image(base.appending(path: files[index])) else { return nil }
        if cache.count >= 6, let far = cache.keys.max(by: { abs($0 - index) < abs($1 - index) }) {
            cache[far] = nil
        }
        cache[index] = img
        return img
    }

    /// A picture `t` of the way from `a` to `b`, see-through parts included.
    private static func blend(_ a: CGImage?, _ b: CGImage?, _ t: Double) -> CGImage? {
        guard let a, let b, let ctx = CGContext(data: nil, width: a.width, height: a.height, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return a ?? b }
        let r = CGRect(x: 0, y: 0, width: a.width, height: a.height)
        ctx.setBlendMode(.plusLighter)   // the two shares simply add up
        ctx.setAlpha(1 - t)
        ctx.draw(a, in: r)
        ctx.setAlpha(t)
        ctx.draw(b, in: r)
        return ctx.makeImage()
    }

    nonisolated static func image(_ url: URL, decodeNow: Bool = true, cache: Bool = true) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: decodeNow,
                                                        kCGImageSourceShouldCache: cache] as CFDictionary)
    }

    /// A mask: where a sleeve, the card or a window shows. Scenes keep these as one-channel
    /// pictures of the transparency alone (scripts/pack-scene.py), handed to Core Animation as
    /// image masks: a quarter of the memory of a picture with colour. A mask that still has its
    /// colour, straight from Blender, is used as it is.
    nonisolated static func mask(_ url: URL) -> CGImage? {
        guard let picture = image(url, decodeNow: false, cache: false) else { return nil }
        guard picture.alphaInfo == .none, picture.bitsPerComponent == 8, picture.bitsPerPixel == 8 else { return image(url) }
        // The samples exactly as stored: no colour matching, which would shift soft edges.
        guard let samples = picture.dataProvider?.data, let provider = CGDataProvider(data: samples) else { return nil }
        // An image mask counts 0 as solid; `decode` turns that round, so 255 is.
        return CGImage(maskWidth: picture.width, height: picture.height, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: picture.bytesPerRow, provider: provider, decode: [1, 0], shouldInterpolate: true)
    }
}

/// A piece of a scene's picture around its wall, for previewing lyrics in Settings.
struct WallPreview {
    let image: CGImage
    /// The wall's corners in `image`, 0 to 1 with the origin top left, in `scene.json`'s order.
    let corners: [CGPoint]
    let light: CGFloat
}
