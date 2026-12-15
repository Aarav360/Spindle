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
}

/// The rendered room, filling the screen.
///
/// Layers, bottom to top, all in the plate's pixel coordinates (origin bottom left):
///   plate        the Blender render, with blank sleeves, a blank label and no arm
///   sleeves      album art warped onto each sleeve front, multiplied with the plate so
///                the room's light and shadows fall across it, cut to the visible part
///   label        album art in the record's plane, multiplied the same way; it spins
///   arm          one pre-rendered tonearm frame at a time
@MainActor
final class PlateSceneView: NSView, DesktopScene {
    private let assets: SceneAssets
    private let root = CALayer()
    private let scene = CALayer()
    private let labelPlane = CALayer()
    private let labelDisc = CALayer()
    private var sleeveArt: [CALayer] = []   // layout.sleeves order: now playing, then recent-0...3
    private let armLayer = CALayer()
    private let spin: RecordSpin
    private let arm: ArmAnimator

    private(set) var isFrozen = false
    var lowPower: Bool {
        get { spin.lowPower }
        set { spin.lowPower = newValue }
    }

    /// Side of the square that art is laid out in before it is warped into place.
    private static let artSide: CGFloat = 512
    private static let defaultLabel = CGColor(red: 0.52, green: 0.10, blue: 0.08, alpha: 1)

    init(frame: CGRect, assets: SceneAssets) {
        self.assets = assets
        spin = RecordSpin(layer: labelDisc)
        arm = ArmAnimator(layer: armLayer, assets: assets)
        super.init(frame: frame)
        layer = root            // layer-hosting: we own the whole layer tree
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        root.backgroundColor = .black
        build()
        fit()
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
        labelDisc.contents = nowArt
        labelDisc.backgroundColor = nowArt == nil ? Self.defaultLabel : nil
        for (i, layer) in sleeveArt.enumerated() {
            let name = assets.layout.sleeves[i].name
            var art: CGImage?
            if i == 0 {
                art = nowArt
            } else {
                // recent-3 is the front of the stack: the song before this one.
                let back = 3 - (i - 1)
                if back < model.recent.count {
                    art = model.recent[back].artwork.cgImage(forProposedRect: nil, context: nil, hints: nil)
                }
            }
            layer.contents = art ?? assets.placeholders[name]
        }
        CATransaction.commit()

        let playing = np?.state == .playing
        arm.progress = model.trackProgress
        arm.setPlaying(playing, animated: animated)
        spin.setPlaying(playing, animated: animated)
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

    // MARK: - Building

    /// Scale the plate to fill the view, cropping the edges if the shapes differ.
    private func fit() {
        let size = assets.layout.size
        let s = max(bounds.width / size.width, bounds.height / size.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.frame = bounds
        scene.bounds = CGRect(origin: .zero, size: size)
        scene.position = CGPoint(x: bounds.midX, y: bounds.midY)
        scene.transform = CATransform3DMakeScale(s, s, 1)
        CATransaction.commit()
    }

    private func build() {
        let layout = assets.layout
        let n = Self.artSide
        let square = [CGPoint(x: 0, y: n), CGPoint(x: n, y: n), CGPoint(x: n, y: 0), CGPoint(x: 0, y: 0)]
        let multiply = CIFilter(name: "CIMultiplyBlendMode")

        scene.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        scene.contents = assets.plate
        scene.contentsGravity = .resize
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
            let plane = Self.plane(mapping: square, to: corners, side: n)
            let art = CALayer()
            art.frame = CGRect(x: 0, y: 0, width: n, height: n)
            art.contentsGravity = .resizeAspectFill
            art.masksToBounds = true
            plane.addSublayer(art)
            container.addSublayer(plane)
            scene.addSublayer(container)
            sleeveArt.append(art)
        }

        // Label.
        let labelCorners = layout.label.map { layout.pixel($0) }
        let lp = Self.plane(mapping: square, to: labelCorners, side: n, into: labelPlane)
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
    }

    /// A layer whose content square (0...side) appears on screen at `corners`.
    private static func plane(mapping square: [CGPoint], to corners: [CGPoint], side: CGFloat, into layer: CALayer = CALayer()) -> CALayer {
        layer.anchorPoint = .zero
        layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        layer.position = .zero
        if let h = Homography(from: square, to: corners) {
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
        guard let p = progress?() else { return }
        let target = plan.frameIndex(progress: p)
        if target != index { show(target) }
    }
}
