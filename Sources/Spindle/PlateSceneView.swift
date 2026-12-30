import AppKit
import QuartzCore
import SpindleCore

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
    /// Whether curtains (the Night Train's) close while the music is paused.
    var curtains = true
    /// What time it is outside, in scenes with a moving day (the Greenhouse).
    var sky = SkyTime.cycle()
    var lyrics: LyricsStyle = .off
    var wallLyric: WallLyricStyle = .default
    var paused = PausedLyrics()
}

/// The rendered room, filling the screen; or in wallpaper mode just the turntable,
/// standing on the user's own wallpaper at the bottom of the screen.
///
/// Layers, bottom to top, all in the plate's pixel coordinates (origin bottom left):
///   plate        the Blender render, with blank sleeves, a blank label and no arm; in the
///                Greenhouse, the same room drawn by `DayCycle` for the hour it is there
///   scenery      the view through the window, sliding past (the Night Train only)
///   curtains     drawn across the window while the music is paused (the Night Train only)
///   sleeves      album art warped onto each sleeve front, multiplied with the plate so
///                the room's light and shadows fall across it, cut to the visible part
///   card         the song title and artist printed on the little card, the same way
///   card pile    past song cards lying face up beside it, tossed there as songs change
///   wall lyric   the current lyric line painted on the wall
///   label        album art in the record's plane, multiplied the same way; it spins
///   arm          one pre-rendered tonearm frame at a time, a fraction of a degree apart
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
    /// What the wall lyric layer shows now, so it is only drawn again when that changes.
    private var wallDrawn: (text: String?, style: WallLyricStyle, bright: Bool)?
    /// The words on the subtitle band, if any (the lyric, or "Paused").
    private var subtitleText: String?
    /// Whether the music plays, as the lyrics see it.
    private var lyricsPlaying = true
    /// While paused: when the paused look starts (`CACurrentMediaTime`), after the chosen delay.
    private var pauseStart: CFTimeInterval?
    private var scenery: SceneryLayer?
    private var curtains: CurtainAnimator?
    private var day: DayCycle?
    private var dayFailed = false
    /// Daylight on the pane behind the lyric: dark ink then, instead of the scene's own.
    private var brightWall = false
    private var playing = false
    private let armLayer = CALayer()
    private let spin: RecordSpin
    private let arm: ArmAnimator

    private(set) var isFrozen = false
    var lowPower: Bool {
        get { spin.lowPower }
        set { spin.lowPower = newValue; arm.lowPower = newValue; scenery?.lowPower = newValue; curtains?.lowPower = newValue; day?.lowPower = newValue }
    }

    var options = SceneOptions() {
        didSet { if options != oldValue { applyOptions(was: oldValue) } }
    }
    var bottomInset: CGFloat = 0 {
        didSet { if bottomInset != oldValue { fit() } }
    }
    private var wallpaperMode: Bool { assets.layout.plateRect != nil }

    /// Side of the square that art is laid out in before it is warped into place.
    private static let artSide: CGFloat = 512
    /// The card's print, in pixels (the card is 15 × 9.5 cm).
    /// In the card's own proportions, so its print isn't stretched.
    private lazy var cardSize: CGSize = {
        let real = assets.layout.pile?.cardSize ?? CGSize(width: 150, height: 95)
        return CGSize(width: 600, height: (600 * real.height / real.width).rounded())
    }()
    /// The wall lyric's image, before it is warped onto the wall.
    static let wallSize = CGSize(width: 1450, height: 500)
    private static let defaultLabel = CGColor(red: 0.52, green: 0.10, blue: 0.08, alpha: 1)

    init(frame: CGRect, assets: SceneAssets) {
        self.assets = assets
        spin = RecordSpin(layer: labelDisc)
        arm = ArmAnimator(layer: armLayer, assets: assets)
        super.init(frame: frame)
        arm.host = self
        layer = root            // layer-hosting: we own the whole layer tree
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        root.backgroundColor = assets.layout.plateRect == nil ? .black : nil
        build()
        fit()
        applyOptions(was: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            scenery?.startAnywhere()
            fit()   // the display's sharpness is known now
        }
    }

    // MARK: - DesktopScene

    func show(_ model: DisplayModel, animated: Bool) {
        startDay()   // the first time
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
                cardText.contents = TextArt.card(title: title, artist: artist, size: cardSize,
                                                  style: assets.layout.cardStyle ?? .plain)
            }
        }
        CATransaction.commit()

        let playing = np?.state == .playing
        arm.progress = model.trackProgress
        arm.setPlaying(playing, animated: animated)
        spin.setPlaying(playing, animated: animated)
        scenery?.setPlaying(playing && !reduceMotion, animated: animated)
        self.playing = playing
        curtains?.setClosed(!playing && options.curtains, animated: animated)
        day?.setPlaying(playing && !reduceMotion, animated: animated)
        setLyricsPlaying(playing, animated: animated)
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
        curtains?.setFrozen(frozen)
        day?.setFrozen(frozen)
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

    private func applyOptions(was old: SceneOptions?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cardContainer.isHidden = !options.songCard
        pile?.layer.isHidden = !options.songCard
        CATransaction.commit()
        if let old, old.curtains != options.curtains {
            curtains?.setClosed(!playing && options.curtains, animated: true)
        }
        if let old, old.sky != options.sky { day?.setTime(options.sky) }
        // Only lyric settings redraw the lyric (not, say, turning the song card off).
        if old.map({ options.lyrics != $0.lyrics || options.wallLyric != $0.wallLyric || options.paused != $0.paused }) ?? true {
            drawLyric(animated: false)
            updateLyricOpacity(animated: false)
        }
    }

    /// Hands the plate over to the moving day, in the scene that has one. If it can't be drawn, the
    /// plate stays as it is: the scene at dusk.
    private func startDay() {
        guard day == nil, !dayFailed, assets.layout.day != nil else { return }
        guard let room = assets.dayRoom(),
              let d = DayCycle(room: room, layer: plateLayer, time: options.sky, second: assets.daySecond) else {
            dayFailed = true
            return
        }
        d.lowPower = lowPower
        d.onLight = { [weak self] light in self?.relight(light) }
        d.onMove = { [weak assets] second in assets?.daySecond = second }
        day = d
        fit()   // draws it, at the size it is shown
        d.setFrozen(isFrozen)
    }

    /// Brings what lies over the plate in line with the hour: album art, the card and the label are
    /// multiplied with it and follow by themselves, but not the arm, old cards and lyrics.
    private func relight(_ light: DayLight) {
        guard let day = assets.layout.day else { return }
        // In steps too small to see, so the arm isn't drawn again for nothing.
        let exact = light.daylight(on: day.table)
        let daylight = (exact * 100).rounded() / 100
        arm.daylight = daylight
        pile?.setDaylight(daylight, coming: exact > 0)
        let bright = light.brightness(of: day.wall) > 0.54
        if bright != brightWall {
            brightWall = bright
            drawLyric(animated: !isFrozen)
        }
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Draws the lyric line (or "❚❚ Paused") on the wall or the subtitle band. Only draws
    /// when what's shown changes; nothing runs between lines.
    private func drawLyric(animated: Bool) {
        let style = lyricStyle
        var text = style == .off ? nil : lyric
        // "Show Paused": once the pause has lasted the chosen time, the line becomes "❚❚ Paused".
        // Core Animation holds the line until then, so no timer waits for it.
        var delay: CFTimeInterval = 0
        if text != nil, options.paused.mode == .showPaused, let start = pauseStart {
            text = PausedLyrics.pausedText
            if animated { delay = max(0, start - CACurrentMediaTime()) }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, on) in [(wallLyric, style == .wall), (subtitle, style == .subtitles)] {
            let shown = on ? text : nil
            if layer === wallLyric {
                if let d = wallDrawn, d.text == shown, d.style == options.wallLyric, d.bright == brightWall { continue }
                wallDrawn = (shown, options.wallLyric, brightWall)
            } else {
                if shown == subtitleText, layer.contents != nil || shown == nil { continue }
                subtitleText = shown
            }
            if animated {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = reduceMotion ? 0.01 : 0.35
                if delay > 0 {
                    fade.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
                    fade.fillMode = .backwards   // the line stays until then
                }
                layer.add(fade, forKey: "fade")
            }
            guard let shown else {
                layer.contents = nil
                continue
            }
            if layer === wallLyric {
                layer.contents = TextArt.wallLyric(shown, size: Self.wallSize, style: options.wallLyric,
                                                    light: brightWall ? 0.16 : assets.wallLight)
            } else {
                layoutSubtitle(shown)
            }
        }
        CATransaction.commit()
    }

    /// The music paused or played again: what the lyrics do then is up to the settings.
    private func setLyricsPlaying(_ playing: Bool, animated: Bool) {
        guard playing != lyricsPlaying else { return }
        lyricsPlaying = playing
        // Played again before the pause had lasted long enough: nothing has changed on screen yet.
        let unseen = playing && (pauseStart ?? 0) > CACurrentMediaTime()
        let animate = animated && !isFrozen
        pauseStart = playing ? nil : CACurrentMediaTime() + (animate ? options.paused.delay : 0)
        updateLyricOpacity(animated: animate)
        if options.paused.mode == .showPaused {
            if unseen {
                wallLyric.removeAnimation(forKey: "fade")
                subtitle.removeAnimation(forKey: "fade")
            }
            drawLyric(animated: animate && !unseen)
        }
    }

    /// The lyric layers' opacity: the style's, and less while paused if the settings say so.
    /// A pause's change waits out its delay inside Core Animation, so nothing runs meanwhile.
    private func updateLyricOpacity(animated: Bool) {
        let paused = options.paused
        for (layer, base) in [(wallLyric, options.wallLyric.opacity), (subtitle, 1.0)] {
            let target = Float(paused.opacity(base: base, playing: lyricsPlaying))
            let current = layer.presentation()?.opacity ?? layer.opacity
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: "pause")
            layer.opacity = target
            if animated, current != target {
                let a = CABasicAnimation(keyPath: "opacity")
                a.fromValue = current
                a.toValue = target
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                if lyricsPlaying {
                    a.duration = reduceMotion ? 0.01 : PausedLyrics.returnDuration
                } else {
                    a.duration = reduceMotion ? 0.01 : max(paused.mode.fadeDuration, 0.01)
                    a.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + paused.delay
                    a.fillMode = .backwards   // stays as it is until then
                }
                layer.add(a, forKey: "pause")
            }
            CATransaction.commit()
        }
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
        if let day {
            let k = min(1, s * (window?.backingScaleFactor ?? 1))   // no more pixels than are shown
            day.setSize(width: Int((size.width * k).rounded()), height: Int((size.height * k).rounded()))
        }
        if let subtitleText, lyricStyle == .subtitles { layoutSubtitle(subtitleText) }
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
        if let s = SceneryLayer(assets: assets) {
            scene.addSublayer(s.layer)
            scenery = s
        }
        if let c = CurtainAnimator(assets: assets) {
            c.host = self
            scene.addSublayer(c.layer)
            curtains = c
        }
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
            let size = cardSize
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
        arm.reset()

        // Subtitles sit on top, in screen coordinates.
        subtitle.contentsGravity = .resize
        root.addSublayer(subtitle)
    }

    /// A layer whose content rectangle (`size`) appears on screen at `corners`.
    static func plane(mapping rect: [CGPoint], to corners: [CGPoint], size: CGSize, into layer: CALayer = CALayer()) -> CALayer {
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

/// Moves the tonearm through its pre-rendered frames, always showing the one nearest to
/// where the arm is, so it stays sharp. Frames are a fraction of a degree apart, so each
/// change is a pixel or two. The arm heads for where it should be: quickly when far off
/// (play, pause, a new song, a seek), easing in as it arrives, then creeping on with the
/// song. Nothing runs while it is at rest or the scene is frozen.
@MainActor
final class ArmAnimator {
    private let layer: CALayer
    private let assets: SceneAssets
    private var plan: ArmPlan { assets.plan }
    /// Swings are timed to the display this view is on.
    weak var host: NSView?
    var progress: (@MainActor () -> Double?)?
    var lowPower = false {
        didSet { if lowPower != oldValue { restartTimers() } }
    }

    /// The arm's angle in degrees, and how fast it is swinging.
    private(set) var angle: Double
    private var velocity = 0.0
    private var playing = false
    private var frozen = false
    private var shown: Int?
    /// How far the light on the arm is from the scene's own (0) to noon (1).
    var daylight = 0.0 {
        didSet { if daylight != oldValue { shown = nil; if !frozen { draw() } } }
    }
    private var link: CADisplayLink?
    private var swingTimer: Timer?   // only where there's no display (snapshots)
    private var lastTick: CFTimeInterval = 0
    private var followTimer: Timer?

    /// While following the song, a jump bigger than this (a seek) is swung rather than crept.
    private static let followGap = 1.5

    init(layer: CALayer, assets: SceneAssets) {
        self.layer = layer
        self.assets = assets
        angle = assets.plan.restAngle
    }

    /// Puts the arm at rest. Called when the scene is built.
    func reset() {
        stopSwing()
        stopFollow()
        angle = plan.restAngle
        shown = nil
        draw()
        updateFollow()
    }

    private var target: Double {
        playing ? plan.angle(progress: progress?() ?? 0) : plan.restAngle
    }

    func setPlaying(_ playing: Bool, animated: Bool) {
        self.playing = playing
        guard !frozen else { return }   // caught up on unfreezing
        let target = self.target
        if !animated {
            stopSwing()
            angle = target
            draw()
        } else if !swinging, abs(target - angle) > Self.followGap {
            startSwing()
        }
        updateFollow()
    }

    func setFrozen(_ frozen: Bool) {
        guard frozen != self.frozen else { return }
        self.frozen = frozen
        if frozen {
            stopSwing()
            stopFollow()
        } else {
            // Wherever it got to, the arm is simply where it should be once the scene shows again.
            angle = target
            draw()
            updateFollow()
        }
    }

    /// Shows the frame nearest to the arm's angle.
    private func draw() {
        let i = plan.frameIndex(for: angle)
        guard i != shown, let image = assets.armFrame(i, daylight: daylight) else { return }
        shown = i
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
    }

    // MARK: Swinging

    private var swinging: Bool { link != nil || swingTimer != nil }

    private func startSwing() {
        stopFollow()
        lastTick = CACurrentMediaTime()
        let fps: Float = lowPower ? 30 : 60
        if let host {
            let proxy = LinkTarget { [weak self] in self?.swing() }
            let l = host.displayLink(target: proxy, selector: #selector(LinkTarget.tick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: fps / 2, maximum: fps, preferred: fps)
            l.add(to: .main, forMode: .common)
            link = l
        } else {
            let t = Timer(timeInterval: 1.0 / Double(fps), repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.swing() }
            }
            RunLoop.main.add(t, forMode: .common)
            swingTimer = t
        }
    }

    private func swing() {
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 0.05)   // a stalled tick shouldn't fling the arm
        lastTick = now
        let target = self.target
        (angle, velocity) = ArmChase.step(position: angle, velocity: velocity, target: target, dt: dt)
        draw()
        if angle == target && velocity == 0 {
            stopSwing()
            updateFollow()
        }
    }

    private func stopSwing() {
        link?.invalidate()
        link = nil
        swingTimer?.invalidate()
        swingTimer = nil
        velocity = 0
    }

    private func restartTimers() {
        if swinging { stopSwing(); startSwing() }
        if followTimer != nil { stopFollow(); updateFollow() }
    }

    // MARK: Following

    /// While a song plays and the arm is on target, check every half second (every second in
    /// Low Power Mode) whether the next frame is due. In a four-minute song that's a new frame
    /// every two seconds or so, each a pixel or two on.
    private func updateFollow() {
        let wanted = playing && !frozen && !swinging
        if wanted == (followTimer != nil) { return }
        if wanted {
            let t = Timer(timeInterval: lowPower ? 1 : 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.follow() }
            }
            t.tolerance = 0.1
            RunLoop.main.add(t, forMode: .common)
            followTimer = t
        } else {
            stopFollow()
        }
    }

    private func follow() {
        let target = self.target
        guard abs(target - angle) <= Self.followGap else { return startSwing() }   // a seek
        angle = target
        draw()
    }

    private func stopFollow() {
        followTimer?.invalidate()
        followTimer = nil
    }
}

/// Calls back on every display refresh (a display link needs an Objective-C target).
final class LinkTarget: NSObject {
    private let action: @MainActor () -> Void
    init(_ action: @escaping @MainActor () -> Void) { self.action = action }
    @MainActor @objc func tick(_ link: CADisplayLink) { action() }
}
