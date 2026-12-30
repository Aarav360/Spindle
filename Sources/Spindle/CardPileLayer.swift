import AppKit
import ImageIO
import QuartzCore
import SpindleCore

/// The song cards tossed aside, lying face up on the console right of the stand. When the
/// song changes, the card in the stand flies out of it, turning as it falls flat, lands
/// and slides to a stop on top of the pile, while the stand shows the new song.
///
/// Each card is a flat picture laid into the scene in perspective, lit the way card stock
/// lying at that spot is lit in the render, with a soft shadow under it. Nothing runs once
/// a card has landed.
@MainActor
final class CardPileLayer {
    /// In the scene's pixel coordinates, the size of the whole image.
    let layer = CALayer()
    private let pile: SceneLayout.Pile
    private let camera: SceneCamera
    private let assets: SceneAssets
    private var shown: [Int: (card: CALayer, shadow: CALayer, noon: CALayer?, song: PileCard)] = [:]
    /// How far the cards are from the scene's own light (0) to noon (1), for scenes with a moving day.
    private(set) var daylight = 0.0
    private var dropNoon: Timer?

    /// Sets `daylight`. Each card's noon picture is as big again as the card, and at night it is
    /// not seen at all, so the cards only have one while there is daylight. `coming` says some is
    /// on its way (the sky is turning, too little to show yet): the pictures are then drawn a
    /// card at a time, so that dawn finds them ready.
    func setDaylight(_ new: Double, coming: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if new > 0 || coming {
            dropNoon?.invalidate()
            dropNoon = nil
            var left = new > 0 ? Int.max : 1
            for id in order where left > 0 && shown[id]?.noon == nil {
                addNoon(to: id)
                left -= 1
            }
        } else if dropNoon == nil, shown.values.contains(where: { $0.noon != nil }) {
            // Not at once: the hour may be on its way back, under a slider in Settings.
            dropNoon = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.dropNoon = nil
                    for id in self.order {
                        self.shown[id]?.noon?.removeFromSuperlayer()
                        self.shown[id]?.noon = nil
                    }
                }
            }
        }
        if new != daylight {
            daylight = new
            for card in shown.values { card.noon?.opacity = Float(new) }
        }
        CATransaction.commit()
    }

    /// The same card in daylight, laid over it as the day comes.
    private func addNoon(to id: Int) {
        guard let entry = shown[id], entry.noon == nil, let map = assets.dayPileLight else { return }
        let rest = pile.pose(of: entry.song)
        let l = CALayer()
        Self.prepare(l, size: texture)
        l.contents = cardImage(entry.song) { [self] u, v in light(at: rest.point(u, v, size: pile.cardSize), from: map) }
        l.opacity = Float(daylight)
        entry.card.addSublayer(l)
        shown[id]?.noon = l
    }
    private var order: [Int] = []
    private let shadowImage: CGImage?

    /// A card's picture, in pixels.
    private let texture: CGSize
    /// The soft edge round a shadow, in texture pixels.
    private static let shadowMargin: CGFloat = 18
    private static let restShadow: Float = 0.32
    private static let tossDuration: CFTimeInterval = 0.95

    init?(assets: SceneAssets) {
        guard let pile = assets.layout.pile, assets.pileLight != nil else { return nil }
        self.pile = pile
        self.assets = assets
        camera = SceneCamera(pile.camera, image: assets.layout.size)
        texture = CGSize(width: 300, height: (300 * pile.cardSize.height / pile.cardSize.width).rounded())
        layer.anchorPoint = .zero
        layer.frame = CGRect(origin: .zero, size: assets.layout.size)
        shadowImage = Self.makeShadow(for: texture)
    }

    /// Shows `cards`, bottom first. With `toss`, a card new since last time flies in from the
    /// stand; returns whether one did.
    @discardableResult
    func show(_ cards: [PileCard], toss: Bool) -> Bool {
        let ids = Set(cards.map(\.id))
        let gone = order.filter { !ids.contains($0) }.compactMap { shown.removeValue(forKey: $0) }
        if !gone.isEmpty {
            // Cards taken away (the bottom one of a full pile, or all of them) fade out together,
            // as one picture, so the ones underneath never show through them.
            let leaving = CALayer()
            leaving.anchorPoint = .zero
            leaving.frame = layer.bounds
            leaving.allowsGroupOpacity = true
            layer.insertSublayer(leaving, at: 0)
            for g in gone {
                leaving.addSublayer(g.shadow)
                leaving.addSublayer(g.card)
            }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = 0.6
            CATransaction.begin()
            CATransaction.setCompletionBlock { leaving.removeFromSuperlayer() }
            leaving.opacity = 0
            leaving.add(fade, forKey: "leave")
            CATransaction.commit()
        }
        order.removeAll { !ids.contains($0) }
        var tossed = false
        for card in cards where shown[card.id] == nil {
            let fly = toss && card.id == cards.last?.id
            add(card, tossed: fly)
            tossed = tossed || fly
        }
        return tossed
    }

    // MARK: - Cards

    private func add(_ card: PileCard, tossed: Bool) {
        let rest = pile.pose(of: card)
        let lit = cardImage(card) { [self] u, v in light(at: rest.point(u, v, size: pile.cardSize)) }
        let shadow = CALayer()
        Self.prepare(shadow, size: shadowSize)
        shadow.contents = shadowImage
        let face = CALayer()
        Self.prepare(face, size: texture)
        face.contents = lit
        layer.addSublayer(shadow)
        layer.addSublayer(face)
        shown[card.id] = (face, shadow, nil, card)
        order.append(card.id)
        if daylight > 0 { addNoon(to: card.id) }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.transform = transform(for: rest) ?? CATransform3DIdentity
        shadow.transform = shadowTransform(for: rest) ?? CATransform3DIdentity
        shadow.opacity = Self.restShadow
        CATransaction.commit()

        guard tossed else { return }
        // It starts as the card in the stand looked, and takes on the light where it lands.
        let stand = cardImage(card) { [self] u, v in standLight(u, v) }
        animateToss(face: face, shadow: shadow, to: rest, from: stand, lit: lit)
    }

    private func animateToss(face: CALayer, shadow: CALayer, to rest: CardPose, from stand: CGImage?, lit: CGImage?) {
        let d = Self.tossDuration
        let fps = 120.0
        let n = Int(d * fps)
        let start = pile.standPose
        var faces: [NSValue] = [], shadows: [NSValue] = [], opacities: [Float] = []
        var lastFace = transform(for: start) ?? CATransform3DIdentity
        var lastShadow = shadowTransform(for: start) ?? CATransform3DIdentity
        for k in 0...n {
            let s = Double(k) / Double(n)
            let pose = Self.tossPose(at: s, from: start, to: rest)
            lastFace = transform(for: pose) ?? lastFace
            lastShadow = shadowTransform(for: pose) ?? lastShadow
            faces.append(NSValue(caTransform3D: lastFace))
            shadows.append(NSValue(caTransform3D: lastShadow))
            // Fainter and wider the higher the card is; none while it is still in the stand.
            let height = max(pose.center.z - pile.tableZ, 0)
            let lift = Float(min(height / 0.1, 1))
            opacities.append(Self.restShadow * (1 - 0.85 * lift) * Float(min(s / 0.3, 1)))
        }
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        func keyframes(_ path: String, _ values: [Any]) -> CAKeyframeAnimation {
            let a = CAKeyframeAnimation(keyPath: path)
            a.values = values
            a.duration = d
            a.calculationMode = .discrete   // one exact frame every 1/120 s
            a.beginTime = now
            return a
        }
        face.add(keyframes("transform", faces), forKey: "toss")
        shadow.add(keyframes("transform", shadows), forKey: "toss")
        shadow.add(keyframes("opacity", opacities), forKey: "toss-shade")
        if let stand {
            let look = CABasicAnimation(keyPath: "contents")
            look.fromValue = stand
            look.toValue = lit
            look.beginTime = now + d * 0.12
            look.duration = d * 0.5
            look.fillMode = .backwards
            face.add(look, forKey: "toss-light")
        }
    }

    /// Where a tossed card is, `s` (0 to 1) of the way through the toss: lifted out of the
    /// stand, thrown in an arc as it tips back flat and turns, then sliding to a stop.
    static func tossPose(at s: Double, from start: CardPose, to rest: CardPose) -> CardPose {
        let lift = 0.035, arc = 0.06
        let tLift = 0.14, tLand = 0.70
        // The share of the way covered in the air, so the card is no faster or slower as it lands.
        let flown = 1 / (1 + (1 - tLand) / (2 * (tLand - tLift)))
        let from = SIMD2(start.center.x, start.center.y), to = SIMD2(rest.center.x, rest.center.y)
        func at(_ q: Double, z: Double, tilt: Double) -> CardPose {
            let xy = from + (to - from) * q
            return CardPose(center: SIMD3(xy.x, xy.y, z), yaw: start.yaw + (rest.yaw - start.yaw) * q, tilt: tilt)
        }
        if s < tLift {
            let t = s / tLift
            var pose = start
            pose.center.z += lift * (1 - (1 - t) * (1 - t))
            return pose
        }
        if s < tLand {
            let t = (s - tLift) / (tLand - tLift)
            let z0 = start.center.z + lift, z1 = rest.center.z
            let z = z0 + (z1 - z0) * t + arc * 4 * t * (1 - t)
            let flat = t * t * (3 - 2 * t)
            return at(flown * t, z: z, tilt: start.tilt * (1 - flat))
        }
        let t = (s - tLand) / (1 - tLand)
        let slid = 1 - (1 - t) * (1 - t)
        return at(flown + (1 - flown) * slid, z: rest.center.z, tilt: 0)
    }

    // MARK: - Placing pictures in the scene

    private var shadowSize: CGSize { Self.shadowSize(for: texture) }

    private static func shadowSize(for texture: CGSize) -> CGSize {
        CGSize(width: texture.width + 2 * shadowMargin, height: texture.height + 2 * shadowMargin)
    }

    private static func prepare(_ l: CALayer, size: CGSize) {
        l.anchorPoint = .zero
        l.bounds = CGRect(origin: .zero, size: size)
        l.position = .zero
        l.contentsGravity = .resize
        l.allowsEdgeAntialiasing = true
        l.minificationFilter = .trilinear   // seen at a slant the print shrinks a lot: keep it smooth
        l.actions = ["transform": NSNull(), "contents": NSNull(), "opacity": NSNull()]
    }

    private func transform(_ size: CGSize, onto corners: [SIMD3<Double>]) -> CATransform3D? {
        let rect = [CGPoint(x: 0, y: size.height), CGPoint(x: size.width, y: size.height),
                    CGPoint(x: size.width, y: 0), .zero]
        guard let h = Homography(from: rect, to: corners.map(camera.project)) else { return nil }
        return PlateSceneView.transform(h)
    }

    private func transform(for pose: CardPose) -> CATransform3D? {
        transform(texture, onto: pose.corners(size: pile.cardSize))
    }

    /// The card's shadow on the console, thrown down and away from the lamp, which is up
    /// and behind to the right; a little to the left and in front even when lying flat.
    private func shadowTransform(for pose: CardPose) -> CATransform3D? {
        let grow = Double(shadowSize.width / texture.width)
        let size = CGSize(width: pile.cardSize.width * grow,
                          height: pile.cardSize.height * Double(shadowSize.height / texture.height))
        let corners = pose.corners(size: size).map { c -> SIMD3<Double> in
            let h = max(c.z - pile.tableZ, 0)
            return SIMD3(c.x - 0.0015 - 0.35 * h, c.y - 0.002 - 0.4 * h, pile.tableZ)
        }
        return transform(shadowSize, onto: corners)
    }

    // MARK: - Pictures

    /// The song printed on card stock, coloured texel by texel by `light(u, v)`: `u` from the
    /// left edge (-½) to the right (½), `v` from the bottom (-½) to the top (½).
    private func cardImage(_ card: PileCard, light: (Double, Double) -> SIMD3<Float>) -> CGImage? {
        let w = Int(texture.width), h = Int(texture.height)
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for j in 0..<h {
            let v = 0.5 - (Double(j) + 0.5) / Double(h)
            for i in 0..<w {
                let c = light((Double(i) + 0.5) / Double(w) - 0.5, v)
                let k = (j * w + i) * 4
                px[k] = UInt8(min(max(c.x, 0), 255))
                px[k + 1] = UInt8(min(max(c.y, 0), 255))
                px[k + 2] = UInt8(min(max(c.z, 0), 255))
            }
        }
        let ink = TextArt.card(title: card.title, artist: card.artist, size: texture,
                               style: assets.layout.cardStyle ?? .plain)
        return px.withUnsafeMutableBytes { buf -> CGImage? in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            if let ink {
                ctx.setBlendMode(.multiply)   // dark ink printed on the lit card
                ctx.draw(ink, in: CGRect(origin: .zero, size: texture))
            }
            if let outline = assets.layout.cardOutline, outline.count > 2 {
                // Cut the picture to the card's shape: clear everything between the edge and the outline.
                let cut = CGMutablePath()
                cut.addRect(CGRect(origin: .zero, size: texture))
                cut.addLines(between: outline.map { CGPoint(x: $0[0] * texture.width, y: $0[1] * texture.height) })
                cut.closeSubpath()
                ctx.setBlendMode(.clear)
                ctx.addPath(cut)
                ctx.fillPath(using: .evenOdd)
            }
            return ctx.makeImage()
        }
    }

    /// Card stock lying flat at `p`, as the render lit it.
    private func light(at p: SIMD3<Double>, from noon: PixelMap? = nil) -> SIMD3<Float> {
        guard let map = noon ?? assets.pileLight else { return SIMD3(225, 214, 190) }
        let a = pile.lightArea
        let x = (p.x - a[0]) / (a[2] - a[0]) * Double(map.width)
        let y = (a[3] - p.y) / (a[3] - a[1]) * Double(map.height)
        return map.sample(x, y)
    }

    /// The card in the stand as the render shows it. The stand hides its bottom edge, so
    /// the lowest part takes the colour just above.
    private func standLight(_ u: Double, _ v: Double) -> SIMD3<Float> {
        guard let crop = assets.standCard else { return light(at: pile.standPose.point(u, v, size: pile.cardSize)) }
        let p = camera.project(pile.standPose.point(u, max(v, -0.36), size: pile.cardSize))
        let top = Double(assets.layout.size.height) - Double(p.y)   // pixels from the top of the image
        return crop.map.sample(Double(p.x) - Double(crop.origin.x), top - Double(crop.origin.y))
    }

    /// A soft dark rectangle: the card's shadow, a little blurred at the edges.
    private static func makeShadow(for texture: CGSize) -> CGImage? {
        let size = shadowSize(for: texture)
        let w = Int(size.width), h = Int(size.height)
        let m = Double(shadowMargin)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        func ramp(_ d: Double, _ half: Double) -> Double {   // 1 well inside, 0 a margin outside
            let t = min(max((half + m * 0.6 - abs(d)) / (m * 1.2), 0), 1)
            return t * t * (3 - 2 * t)
        }
        for j in 0..<h {
            for i in 0..<w {
                let a = ramp(Double(i) + 0.5 - Double(w) / 2, Double(texture.width) / 2)
                    * ramp(Double(j) + 0.5 - Double(h) / 2, Double(texture.height) / 2)
                px[(j * w + i) * 4 + 3] = UInt8(a * 255)
            }
        }
        return px.withUnsafeMutableBytes { buf -> CGImage? in
            CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }
}

/// An image's pixels, to read colours from. Rows run from the top.
struct PixelMap {
    let width: Int
    let height: Int
    private let data: [UInt8]   // RGBA

    /// `crop` is in the image's pixels, origin top left.
    init?(_ image: CGImage, crop: CGRect? = nil) {
        let r = (crop ?? CGRect(x: 0, y: 0, width: image.width, height: image.height)).integral
        let w = Int(r.width), h = Int(r.height)
        guard w > 0, h > 0 else { return nil }
        var d = [UInt8](repeating: 0, count: w * h * 4)
        let ok = d.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: -r.minX, y: r.maxY - CGFloat(image.height),
                                       width: CGFloat(image.width), height: CGFloat(image.height)))
            return true
        }
        guard ok else { return nil }
        width = w
        height = h
        data = d
    }

    /// The colour at (`x`, `y`) pixels from the top left, 0 to 255, blended between pixels
    /// and held at the edges.
    func sample(_ x: Double, _ y: Double) -> SIMD3<Float> {
        let fx = min(max(x - 0.5, 0), Double(width - 1)), fy = min(max(y - 0.5, 0), Double(height - 1))
        let x0 = Int(fx), y0 = Int(fy)
        let x1 = min(x0 + 1, width - 1), y1 = min(y0 + 1, height - 1)
        let tx = Float(fx - Double(x0)), ty = Float(fy - Double(y0))
        func px(_ x: Int, _ y: Int) -> SIMD3<Float> {
            let k = (y * width + x) * 4
            return SIMD3(Float(data[k]), Float(data[k + 1]), Float(data[k + 2]))
        }
        let top = px(x0, y0) * (1 - tx) + px(x1, y0) * tx
        let bottom = px(x0, y1) * (1 - tx) + px(x1, y1) * tx
        return top * (1 - ty) + bottom * ty
    }
}
