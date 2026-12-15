import AppKit
import QuartzCore
import TurntableCore

/// What a desktop window shows. Either the rendered room (`PlateSceneView`) or, if its
/// files are missing, the drawn placeholder turntable (`TurntableSceneView`).
@MainActor
protocol DesktopScene: NSView {
    var isFrozen: Bool { get }
    var lowPower: Bool { get set }
    func setFrozen(_ frozen: Bool)
    func show(_ model: DisplayModel, animated: Bool)
    /// The record's area in this view's coordinates: when it is hidden, nothing worth seeing moves.
    var recordRect: CGRect { get }
    var options: SceneOptions { get set }
    /// Height at the bottom of the screen that the Dock may cover.
    var bottomInset: CGFloat { get set }
    func showLyric(_ text: String?)
}

/// What the menu turns on and off in a scene.
struct SceneOptions: Equatable {
    var songCard = true
    var lyrics: LyricsStyle = .off
}

/// The rendered room, filling the screen; or in wallpaper mode just the turntable,
/// standing on the user's own wallpaper at the bottom of the screen.
///
/// Layers, bottom to top, all in the plate's pixel coordinates (origin bottom left):
///   plate        the Blender render, with blank sleeves, a blank label and no arm
///   sleeves      album art warped onto each sleeve front, multiplied with the plate so
///                the room's light and shadows fall across it, cut to the visible part
///   card         the song title and artist printed on the little card, the same way
///   card pile    past song cards lying face up beside it, tossed there as songs change
///   wall lyric   the current lyric line painted on the wall
///   label        album art in the record's plane, multiplied the same way; it spins
///   arm          one pre-rendered tonearm frame at a time
/// and on top, in screen coordinates, the subtitle band for lyrics.
@MainActor
final class PlateSceneView: NSView, DesktopScene {
    private let assets: SceneAssets
    private let root = CALayer()
    private let scene = CALayer()
    private let labelPlane = CALayer()
    private let labelDisc = CALayer()
    private var sleeveArt: [CALayer] = []   // in layout.sleeves order
    private let plateLayer = CALayer()
    private let backdropLayer = CALayer()
    /// Wallpaper mode with the icons hidden: the user's wallpaper, drawn under the turntable.
    var backdrop: Wallpaper.Image? {
        didSet {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            backdropLayer.contents = backdrop?.image
            backdropLayer.contentsGravity = backdrop?.fills == false ? .resizeAspect : .resizeAspectFill
            backdropLayer.backgroundColor = backdrop?.fill
            backdropLayer.frame = bounds
            CATransaction.commit()
        }
    }
    private let cardContainer = CALayer()
    private let cardText = CALayer()
    private var cardKey: String?
    /// Past song cards, tossed aside face up; `nil` if the scene has nowhere to put them.
    private var pile: CardPileLayer?
    private var pileShown = false
    /// What each cover layer shows (a song ID, or "" for the stand-in), so a cover only
    /// fades when it really changes, not on every redraw.
    private var labelKey: String?
    private var sleeveKeys: [String?] = []
    private let wallLyric = CALayer()
    private let subtitle = CALayer()
    private var lyric: String?
    private let armLayer = CALayer()
    private let spin: RecordSpin
    private let arm: ArmAnimator

    private(set) var isFrozen = false
    var lowPower: Bool {
        get { spin.lowPower }
        set { spin.lowPower = newValue }
    }

    var options = SceneOptions() {
        didSet { if options != oldValue { applyOptions() } }
    }
    var bottomInset: CGFloat = 0 {
        didSet { if bottomInset != oldValue { fit() } }
    }
    private var wallpaperMode: Bool { assets.layout.plateRect != nil }

    /// Side of the square that art is laid out in before it is warped into place.
    private static let artSide: CGFloat = 512
    /// The card's print, in pixels (the card is 15 × 9.5 cm).
    private static let cardSize = CGSize(width: 600, height: 380)
    private static let wallSize = CGSize(width: 1450, height: 500)
    private static let defaultLabel = CGColor(red: 0.52, green: 0.10, blue: 0.08, alpha: 1)

    init(frame: CGRect, assets: SceneAssets) {
        self.assets = assets
        spin = RecordSpin(layer: labelDisc)
        arm = ArmAnimator(layer: armLayer, assets: assets)
        super.init(frame: frame)
        layer = root            // layer-hosting: we own the whole layer tree
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        root.backgroundColor = assets.layout.plateRect == nil ? .black : nil
        build()
        fit()
        applyOptions()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fit()
    }

    // MARK: - DesktopScene

    func show(_ model: DisplayModel, animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let np = model.nowPlaying
        let nowArt = np == nil ? nil : model.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        let nowKey = nowArt == nil ? "" : np?.track.id ?? ""
        // A song change cross-fades every cover that changed, together, while the record
        // keeps turning; the front of the stack follows a beat later, like a sleeve put away.
        let fade = animated && !isFrozen
        if labelKey != nowKey {
            if fade, labelKey != nil { Self.crossfade(labelDisc, duration: 0.7) }
            labelKey = nowKey
            labelDisc.contents = nowArt
            labelDisc.backgroundColor = nowArt == nil ? Self.defaultLabel : nil
        }
        if sleeveKeys.count != sleeveArt.count { sleeveKeys = Array(repeating: nil, count: sleeveArt.count) }
        for (i, layer) in sleeveArt.enumerated() {
            let name = assets.layout.sleeves[i].name
            var art: CGImage?
            var key = ""
            var delay = 0.0
            if name == "now-playing" {
                art = nowArt
                key = nowKey
            } else if let k = Int(name.dropFirst("recent-".count)) {
                // recent-3 is the front of the stack: the song before this one.
                let back = 3 - k
                if back >= 0, back < model.recent.count {
                    art = model.recent[back].artwork.cgImage(forProposedRect: nil, context: nil, hints: nil)
                    key = model.recent[back].id
                }
                delay = 0.15 + 0.08 * Double(max(back, 0))
            }
            guard sleeveKeys[i] != key else { continue }
            if fade, sleeveKeys[i] != nil { Self.crossfade(layer, duration: 0.7, delay: delay) }
            sleeveKeys[i] = key
            layer.contents = art ?? assets.placeholders[name]
        }
        // A song change tosses the last song's card onto the pile. The flying card covers the
        // one in the stand as it leaves, so the stand can show the new song straight away.
        var tossed = false
        if let pile {
            tossed = pile.show(model.pile.cards, toss: fade && pileShown && options.songCard)
            pileShown = true
        }
        if assets.layout.card != nil {
            let title = np.map { $0.isAd ? "Advertisement" : $0.track.title } ?? ""
            let artist = np.flatMap { $0.isAd ? nil : $0.track.artist } ?? ""
            let key = title + "\u{1}" + artist
            if key != cardKey {
                if fade, cardKey != nil, !tossed { Self.crossfade(cardText, duration: 0.5, delay: 0.1) }
                cardKey = key
                cardText.contents = TextArt.card(title: title, artist: artist, size: Self.cardSize)
            }
        }
        CATransaction.commit()

        let playing = np?.state == .playing
        arm.progress = model.trackProgress
        arm.setPlaying(playing, animated: animated)
        spin.setPlaying(playing, animated: animated)
    }

    /// Fades a layer from what it shows now to whatever it is given next, after `delay`
    /// (holding the old picture until then).
    private static func crossfade(_ layer: CALayer, duration: CFTimeInterval, delay: CFTimeInterval = 0) {
        let t = CATransition()
        t.type = .fade
        t.duration = duration
        t.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        if delay > 0 {
            t.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
            t.fillMode = .backwards
        }
        layer.add(t, forKey: "crossfade")
    }

    func setFrozen(_ frozen: Bool) {
        guard frozen != isFrozen else { return }
        isFrozen = frozen
        RecordSpin.setFrozen(frozen, root: root)
        arm.setFrozen(frozen)
    }

    var recordRect: CGRect {
        let r = assets.layout.recordRect
        return scene.convert(r, to: root)
    }

    func showLyric(_ text: String?) {
        guard text != lyric else { return }
        lyric = text
        drawLyric(animated: !isFrozen)
    }

    // MARK: - Lyrics and options

    private var lyricStyle: LyricsStyle {
        // Wallpaper mode has no wall to paint on.
        options.lyrics == .wall && assets.layout.wall == nil ? .subtitles : options.lyrics
    }

    private func applyOptions() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cardContainer.isHidden = !options.songCard
        pile?.layer.isHidden = !options.songCard
        CATransaction.commit()
        drawLyric(animated: false)
    }

    private func drawLyric(animated: Bool) {
        let style = lyricStyle
        let text = style == .off ? nil : lyric
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, on) in [(wallLyric, style == .wall), (subtitle, style == .subtitles)] {
            if animated {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.35
                layer.add(fade, forKey: "fade")
            }
            guard on, let text else {
                layer.contents = nil
                continue
            }
            if layer === wallLyric {
                layer.contents = TextArt.wallLyric(text, size: Self.wallSize, colour: assets.wallInk)
            } else {
                layoutSubtitle(text)
            }
        }
        CATransaction.commit()
    }

    private func layoutSubtitle(_ text: String) {
        let scale = window?.backingScaleFactor ?? 2
        let point = min(max(bounds.height * 0.024, 17), 30)
        guard let image = TextArt.subtitle(text, maxWidth: min(bounds.width * 0.7, 900), pointSize: point, scale: scale) else { return }
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        subtitle.contents = image
        subtitle.contentsScale = scale
        subtitle.frame = CGRect(x: (bounds.width - size.width) / 2, y: bottomInset + bounds.height * 0.05,
                                width: size.width, height: size.height)
    }

    // MARK: - Building

    /// The room fills the view, cropping the edges if the shapes differ. In wallpaper mode
    /// the turntable stands centred at the bottom, clear of the Dock.
    private func fit() {
        let layout = assets.layout
        let size = layout.size
        let s: CGFloat, origin: CGPoint
        if wallpaperMode {
            let pf = layout.plateFrame
            let free = bounds.height - bottomInset
            s = min(bounds.width * 0.36 / pf.width, free * 0.42 / pf.height)
            origin = CGPoint(x: bounds.midX - s * pf.midX, y: bottomInset + free * 0.03 - s * pf.minY)
        } else {
            s = max(bounds.width / size.width, bounds.height / size.height)
            origin = CGPoint(x: bounds.midX - s * size.width / 2, y: bounds.midY - s * size.height / 2)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.frame = bounds
        backdropLayer.frame = bounds
        scene.bounds = CGRect(origin: .zero, size: size)
        scene.position = origin
        scene.transform = CATransform3DMakeScale(s, s, 1)
        CATransaction.commit()
        if let lyric, lyricStyle == .subtitles { layoutSubtitle(lyric) }
    }

    private func build() {
        let layout = assets.layout
        let n = Self.artSide
        let square = [CGPoint(x: 0, y: n), CGPoint(x: n, y: n), CGPoint(x: n, y: 0), CGPoint(x: 0, y: 0)]
        let multiply = CIFilter(name: "CIMultiplyBlendMode")

        backdropLayer.masksToBounds = true
        root.addSublayer(backdropLayer)
        scene.anchorPoint = .zero
        plateLayer.frame = layout.plateFrame
        plateLayer.contents = assets.plate
        plateLayer.contentsGravity = .resize
        scene.addSublayer(plateLayer)
        root.addSublayer(scene)

        // Sleeves.
        for (i, sleeve) in layout.sleeves.enumerated() {
            let rect = layout.pixelRect(sleeve.maskRect)
            let container = CALayer()
            container.frame = rect
            container.compositingFilter = multiply
            if let mask = assets.masks[i] {
                let m = CALayer()
                m.frame = container.bounds
                m.contents = mask
                container.mask = m
            }
            let corners = sleeve.corners.map { layout.pixel($0) }.map { CGPoint(x: $0.x - rect.minX, y: $0.y - rect.minY) }
            let plane = Self.plane(mapping: square, to: corners, size: CGSize(width: n, height: n))
            let art = CALayer()
            art.frame = CGRect(x: 0, y: 0, width: n, height: n)
            art.contentsGravity = .resizeAspectFill
            art.masksToBounds = true
            plane.addSublayer(art)
            container.addSublayer(plane)
            scene.addSublayer(container)
            sleeveArt.append(art)
        }

        // The song card: printed text, multiplied with the card and cut to its visible part.
        if let card = layout.card {
            let rect = layout.pixelRect(card.maskRect)
            cardContainer.frame = rect
            cardContainer.compositingFilter = multiply
            if let mask = assets.cardMask {
                let m = CALayer()
                m.frame = cardContainer.bounds
                m.contents = mask
                cardContainer.mask = m
            }
            let size = Self.cardSize
            let rectCorners = [CGPoint(x: 0, y: size.height), CGPoint(x: size.width, y: size.height),
                               CGPoint(x: size.width, y: 0), .zero]
            let corners = card.corners.map { layout.pixel($0) }.map { CGPoint(x: $0.x - rect.minX, y: $0.y - rect.minY) }
            let plane = Self.plane(mapping: rectCorners, to: corners, size: size)
            cardText.frame = CGRect(origin: .zero, size: size)
            cardText.contentsGravity = .resize
            plane.addSublayer(cardText)
            cardContainer.addSublayer(plane)
            scene.addSublayer(cardContainer)
        }
        if let p = CardPileLayer(assets: assets) {
            scene.addSublayer(p.layer)
            pile = p
        }

        // Lyrics painted on the wall, behind everything on the console.
        if let wall = layout.wall {
            let size = Self.wallSize
            let rectCorners = [CGPoint(x: 0, y: size.height), CGPoint(x: size.width, y: size.height),
                               CGPoint(x: size.width, y: 0), .zero]
            let plane = Self.plane(mapping: rectCorners, to: wall.map { layout.pixel($0) }, size: size, into: CALayer())
            wallLyric.frame = CGRect(origin: .zero, size: size)
            wallLyric.contentsGravity = .resize
            plane.addSublayer(wallLyric)
            scene.insertSublayer(plane, above: plateLayer)
        }

        // Label.
        let labelCorners = layout.label.map { layout.pixel($0) }
        let lp = Self.plane(mapping: square, to: labelCorners, size: CGSize(width: n, height: n), into: labelPlane)
        lp.compositingFilter = multiply
        labelDisc.frame = CGRect(x: 0, y: 0, width: n, height: n)
        labelDisc.cornerRadius = n / 2
        labelDisc.masksToBounds = true
        labelDisc.contentsGravity = .resizeAspectFill
        labelDisc.backgroundColor = Self.defaultLabel
        lp.addSublayer(labelDisc)
        scene.addSublayer(lp)

        // Tonearm.
        armLayer.frame = layout.pixelRect(layout.arm.rect)
        armLayer.contentsGravity = .resize
        scene.addSublayer(armLayer)
        arm.show(assets.plan.restIndex)

        // Subtitles sit on top, in screen coordinates.
        subtitle.contentsGravity = .resize
        root.addSublayer(subtitle)
    }

    /// A layer whose content rectangle (`size`) appears on screen at `corners`.
    private static func plane(mapping rect: [CGPoint], to corners: [CGPoint], size: CGSize, into layer: CALayer = CALayer()) -> CALayer {
        layer.anchorPoint = .zero
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.position = .zero
        if let h = Homography(from: rect, to: corners) {
            layer.transform = transform(h)
        }
        return layer
    }

    /// The homography as a Core Animation transform. Core Animation multiplies row
    /// vectors (x, y, 0, 1) by the matrix and divides by w, which a 3×3 homography fits.
    static func transform(_ h: Homography) -> CATransform3D {
        let m = h.m.map { CGFloat($0) }
        var t = CATransform3DIdentity
        t.m11 = m[0]; t.m21 = m[1]; t.m41 = m[2]
        t.m12 = m[3]; t.m22 = m[4]; t.m42 = m[5]
        t.m14 = m[6]; t.m24 = m[7]; t.m44 = m[8]
        t.m33 = 1
        return t
    }
}

/// Moves the tonearm by swapping pre-rendered frames: a quick swing onto (or off)
/// the record, then a frame every so often as the song plays on. Nothing runs while
/// the music is paused or the turntable is frozen.
@MainActor
final class ArmAnimator {
    private let layer: CALayer
    private let assets: SceneAssets
    private var plan: ArmPlan { assets.plan }
    private(set) var index: Int
    var progress: (@MainActor () -> Double?)?

    private var playing = false
    private var frozen = false
    private var swing: [Int] = []
    private var swingTimer: Timer?
    private var trackTimer: Timer?

    init(layer: CALayer, assets: SceneAssets) {
        self.layer = layer
        self.assets = assets
        index = assets.plan.restIndex
    }

    func show(_ i: Int) {
        guard let image = assets.armFrame(i) else { return }
        index = i
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
    }

    func setPlaying(_ playing: Bool, animated: Bool) {
        let changed = playing != self.playing
        self.playing = playing
        let target = playing ? plan.frameIndex(progress: progress?() ?? 0) : plan.restIndex
        // Swing when starting or stopping, or when a new song sends the stylus back out.
        if animated && !frozen && (changed || abs(target - index) > 2) {
            startSwing(to: target)
        } else if swing.isEmpty {
            show(target)
        }
        updateTracking()
    }

    func setFrozen(_ frozen: Bool) {
        self.frozen = frozen
        if frozen, let last = swing.last {   // finish a swing instantly rather than mid-air
            stopSwing()
            show(last)
        }
        updateTracking()
    }

    private func startSwing(to target: Int) {
        stopSwing()
        swing = Array(ArmPlan.steps(from: index, to: target).dropFirst())
        guard !swing.isEmpty else { return }
        // About a degree per frame at 30 fps: the arm takes ~0.8 s to reach the record.
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stepSwing() }
        }
        RunLoop.main.add(t, forMode: .common)
        swingTimer = t
    }

    private func stepSwing() {
        guard !swing.isEmpty else { return stopSwing() }
        show(swing.removeFirst())
        if swing.isEmpty {
            stopSwing()
            updateTracking()
        }
    }

    private func stopSwing() {
        swingTimer?.invalidate()
        swingTimer = nil
        swing = []
    }

    /// While a song plays, move the stylus inward with it. Each frame is about a degree,
    /// so in a four-minute song the arm moves every ten seconds or so.
    private func updateTracking() {
        let wanted = playing && !frozen && swing.isEmpty
        if wanted == (trackTimer != nil) { return }
        if wanted {
            let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.track() }
            }
            t.tolerance = 1.5
            RunLoop.main.add(t, forMode: .common)
            trackTimer = t
            track()
        } else {
            trackTimer?.invalidate()
            trackTimer = nil
        }
    }

    private func track() {
        guard swing.isEmpty, let p = progress?() else { return }
        let target = plan.frameIndex(progress: p)
        // A seek moves the stylus further than a few frames: swing there rather than jump.
        if abs(target - index) > 2 {
            startSwing(to: target)
        } else if target != index {
            show(target)
        }
    }
}
