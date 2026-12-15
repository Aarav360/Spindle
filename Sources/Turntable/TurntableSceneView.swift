import AppKit
import QuartzCore
import TurntableCore

/// The placeholder turntable, built from Core Animation layers.
///
/// The record spins with a single repeating Core Animation rotation. The window server
/// runs that animation, so the app itself does no work per frame. `setFrozen(true)`
/// stops every animation in the view (no frames at all) until it is unfrozen.
@MainActor
final class TurntableSceneView: NSView {
    let geometry: TurntableGeometry
    static func textHeight(for s: CGFloat) -> CGFloat { 0.24 * s }

    private let root = CALayer()
    private let plinth = CAGradientLayer()
    private let platter = CALayer()
    private let record = CALayer()
    private let label = CALayer()
    private let sheen = CAGradientLayer()
    private let spindle = CALayer()
    private let armBase = CAGradientLayer()
    private let arm = CALayer()
    private let titleLayer = CATextLayer()
    private let subtitleLayer = CATextLayer()

    private lazy var spin = RecordSpin(layer: record)
    private var armOnRecord = false
    private(set) var isFrozen = false
    var lowPower: Bool {
        get { spin.lowPower }
        set { spin.lowPower = newValue }
    }

    private static let defaultLabelColor = NSColor(calibratedRed: 0.62, green: 0.12, blue: 0.12, alpha: 1).cgColor

    init(height s: CGFloat, scale: CGFloat) {
        geometry = TurntableGeometry(height: s)
        let size = CGSize(width: geometry.plinth.width, height: geometry.plinth.height + Self.textHeight(for: s))
        super.init(frame: CGRect(origin: .zero, size: size))
        layer = root            // layer-hosting: we own the whole layer tree
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        root.frame = bounds
        build(scale: scale)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    // MARK: - Content

    func setText(title: String?, subtitle: String?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        titleLayer.string = title ?? ""
        subtitleLayer.string = subtitle ?? ""
        CATransaction.commit()
    }

    func setArtwork(_ image: NSImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let image, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            label.contents = cg
            label.backgroundColor = nil
        } else {
            label.contents = nil
            label.backgroundColor = Self.defaultLabelColor
        }
        CATransaction.commit()
    }

    /// Spin up (or down) the record and swing the arm on (or off).
    func setPlaying(_ playing: Bool, animated: Bool) {
        setArm(onRecord: playing, animated: animated)
        spin.setPlaying(playing, animated: animated)
    }

    /// Freeze or unfreeze every animation in the view, keeping each exactly where it is.
    func setFrozen(_ frozen: Bool) {
        guard frozen != isFrozen else { return }
        isFrozen = frozen
        RecordSpin.setFrozen(frozen, root: root)
    }

    // MARK: - Animation helpers

    private func setArm(onRecord: Bool, animated: Bool) {
        guard onRecord != armOnRecord else { return }
        armOnRecord = onRecord
        let from = Self.angle(of: arm.presentation() ?? arm)
        let to = onRecord ? geometry.playAngle : geometry.restAngle
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setModelAngle(arm, to)
        if animated {
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = from
            a.toValue = to
            a.duration = 0.8
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            arm.add(a, forKey: "swing")
        }
        CATransaction.commit()
    }

    private static func angle(of layer: CALayer) -> CGFloat {
        let t = layer.transform
        return atan2(t.m12, t.m11)
    }

    private func setModelAngle(_ layer: CALayer, _ angle: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
        CATransaction.commit()
    }

    // MARK: - Building the layers

    private func build(scale: CGFloat) {
        let g = geometry
        let s = g.plinth.height
        let base = Self.textHeight(for: s)   // the plinth sits above the text
        root.contentsScale = scale
        root.masksToBounds = false

        // Wooden plinth.
        plinth.frame = CGRect(x: 0, y: base, width: g.plinth.width, height: g.plinth.height)
        plinth.colors = [rgb(0.42, 0.27, 0.16), rgb(0.27, 0.16, 0.09)]
        plinth.startPoint = CGPoint(x: 0, y: 1)
        plinth.endPoint = CGPoint(x: 1, y: 0)
        plinth.cornerRadius = 0.04 * s
        plinth.borderWidth = 1
        plinth.borderColor = NSColor.black.withAlphaComponent(0.35).cgColor
        plinth.shadowOpacity = 0.45
        plinth.shadowRadius = 0.05 * s
        plinth.shadowOffset = CGSize(width: 0, height: -0.025 * s)
        plinth.shadowPath = CGPath(roundedRect: plinth.bounds, cornerWidth: 0.04 * s, cornerHeight: 0.04 * s, transform: nil)
        root.addSublayer(plinth)

        // Platter and mat.
        platter.bounds = CGRect(x: 0, y: 0, width: 2 * g.platterRadius, height: 2 * g.platterRadius)
        platter.position = g.recordCenter
        platter.cornerRadius = g.platterRadius
        platter.backgroundColor = rgb(0.16, 0.16, 0.17)
        platter.borderWidth = max(1.5, 0.006 * s)
        platter.borderColor = rgb(0.55, 0.55, 0.58)
        plinth.addSublayer(platter)

        // Record: grooves drawn once into a bitmap; the label (album art) rides on it.
        let r = g.recordRadius
        record.bounds = CGRect(x: 0, y: 0, width: 2 * r, height: 2 * r)
        record.position = g.recordCenter
        record.contents = Self.grooveImage(radius: r, scale: scale)
        record.contentsScale = scale
        record.shadowOpacity = 0.5
        record.shadowRadius = 0.012 * s
        record.shadowOffset = CGSize(width: 0, height: -0.004 * s)
        record.shadowPath = CGPath(ellipseIn: record.bounds, transform: nil)
        plinth.addSublayer(record)

        label.bounds = CGRect(x: 0, y: 0, width: 2 * g.labelRadius, height: 2 * g.labelRadius)
        label.position = CGPoint(x: r, y: r)
        label.cornerRadius = g.labelRadius
        label.masksToBounds = true
        label.contentsGravity = .resizeAspectFill
        label.backgroundColor = Self.defaultLabelColor
        record.addSublayer(label)

        // Light catching the grooves. It stays still while the record turns under it.
        sheen.type = .conic
        sheen.frame = record.frame
        sheen.startPoint = CGPoint(x: 0.5, y: 0.5)
        sheen.endPoint = CGPoint(x: 0.5, y: 0)
        let glint = NSColor.white.withAlphaComponent(0.13).cgColor
        let clear = NSColor.white.withAlphaComponent(0).cgColor
        sheen.colors = [clear, glint, clear, clear, clear, glint, clear, clear]
        sheen.locations = [0, 0.08, 0.18, 0.5, 0.52, 0.6, 0.7, 1]
        sheen.cornerRadius = r
        sheen.masksToBounds = true
        let hole = CAShapeLayer()   // keep the label clear of the glint
        let mask = CGMutablePath()
        mask.addRect(sheen.bounds)
        mask.addEllipse(in: CGRect(x: r - g.labelRadius, y: r - g.labelRadius, width: 2 * g.labelRadius, height: 2 * g.labelRadius))
        hole.path = mask
        hole.fillRule = .evenOdd
        sheen.mask = hole
        plinth.addSublayer(sheen)

        let sr = 0.012 * s
        spindle.bounds = CGRect(x: 0, y: 0, width: 2 * sr, height: 2 * sr)
        spindle.position = g.recordCenter
        spindle.cornerRadius = sr
        spindle.backgroundColor = rgb(0.82, 0.82, 0.84)
        plinth.addSublayer(spindle)

        // Tonearm: base, then the arm itself rotating about the pivot.
        let br = 0.075 * s
        armBase.type = .conic
        armBase.bounds = CGRect(x: 0, y: 0, width: 2 * br, height: 2 * br)
        armBase.position = g.pivot
        armBase.cornerRadius = br
        armBase.startPoint = CGPoint(x: 0.5, y: 0.5)
        armBase.endPoint = CGPoint(x: 1, y: 0.5)
        armBase.colors = [rgb(0.85, 0.85, 0.87), rgb(0.55, 0.55, 0.58), rgb(0.9, 0.9, 0.92), rgb(0.6, 0.6, 0.62), rgb(0.85, 0.85, 0.87)]
        armBase.borderWidth = 1
        armBase.borderColor = NSColor.black.withAlphaComponent(0.3).cgColor
        plinth.addSublayer(armBase)

        let thickness = 0.022 * s
        arm.anchorPoint = CGPoint(x: 0, y: 0.5)
        arm.bounds = CGRect(x: 0, y: 0, width: g.armLength - 0.08 * s, height: thickness)
        arm.position = g.pivot
        arm.backgroundColor = rgb(0.80, 0.80, 0.83)
        arm.cornerRadius = thickness / 2
        arm.shadowOpacity = 0.5
        arm.shadowRadius = 0.01 * s
        arm.shadowOffset = CGSize(width: 0.01 * s, height: -0.02 * s)
        arm.transform = CATransform3DMakeRotation(g.restAngle, 0, 0, 1)

        let head = CALayer()                       // headshell, ending at the stylus
        head.frame = CGRect(x: g.armLength - 0.12 * s, y: thickness / 2 - 0.028 * s, width: 0.12 * s, height: 0.056 * s)
        head.backgroundColor = rgb(0.12, 0.12, 0.13)
        head.cornerRadius = 0.01 * s
        arm.addSublayer(head)

        let weight = CALayer()                     // counterweight behind the pivot
        weight.frame = CGRect(x: -0.15 * s, y: thickness / 2 - 0.035 * s, width: 0.1 * s, height: 0.07 * s)
        weight.backgroundColor = rgb(0.45, 0.45, 0.48)
        weight.cornerRadius = 0.015 * s
        arm.addSublayer(weight)

        let cap = CALayer()                        // pivot cap over the arm
        cap.frame = CGRect(x: -0.025 * s, y: thickness / 2 - 0.025 * s, width: 0.05 * s, height: 0.05 * s)
        cap.cornerRadius = 0.025 * s
        cap.backgroundColor = rgb(0.92, 0.92, 0.94)
        arm.addSublayer(cap)
        plinth.addSublayer(arm)

        // Song and artist under the turntable.
        for (layer, size, weight, y) in [
            (titleLayer, 0.075 * s, NSFont.Weight.semibold, base - 0.1 * s),
            (subtitleLayer, 0.058 * s, NSFont.Weight.regular, base - 0.18 * s),
        ] {
            layer.font = NSFont.systemFont(ofSize: size, weight: weight)
            layer.fontSize = size
            layer.foregroundColor = NSColor.white.cgColor
            layer.truncationMode = .end
            layer.contentsScale = scale
            layer.frame = CGRect(x: 0.02 * s, y: y, width: g.plinth.width - 0.04 * s, height: size * 1.3)
            layer.shadowOpacity = 0.6
            layer.shadowRadius = 3
            layer.shadowOffset = CGSize(width: 0, height: -1)
            root.addSublayer(layer)
        }
    }

    /// Black vinyl with fine grooves, a few gaps between tracks, and a smooth run-out.
    private static func grooveImage(radius r: CGFloat, scale: CGFloat) -> CGImage? {
        let px = Int((2 * r * scale).rounded(.up))
        guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let c = CGFloat(px) / 2
        let R = CGFloat(px) / 2
        ctx.setFillColor(CGColor(gray: 0.06, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 0, y: 0, width: px, height: px))

        let outer = R * 0.985, inner = R * 0.36
        let gaps: [CGFloat] = [0.86, 0.73, 0.61, 0.5]   // spaces between songs, as fractions of R
        var rr = outer
        var i = 0
        while rr > inner {
            let isGap = gaps.contains { abs(rr / R - $0) < 0.006 }
            let shade = isGap ? 0.03 : (i % 3 == 0 ? 0.16 : 0.11)
            ctx.setStrokeColor(CGColor(gray: shade, alpha: 1))
            ctx.setLineWidth(max(0.6, scale * 0.35))
            ctx.strokeEllipse(in: CGRect(x: c - rr, y: c - rr, width: 2 * rr, height: 2 * rr))
            rr -= max(1.1, scale * 0.8)
            i += 1
        }
        ctx.setStrokeColor(CGColor(gray: 0.22, alpha: 1))   // the edge of the disc
        ctx.setLineWidth(scale)
        ctx.strokeEllipse(in: CGRect(x: c - outer, y: c - outer, width: 2 * outer, height: 2 * outer))
        return ctx.makeImage()
    }

    private func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        CGColor(red: r, green: g, blue: b, alpha: 1)
    }
}

extension TurntableSceneView: DesktopScene {
    func show(_ model: DisplayModel, animated: Bool) {
        let np = model.nowPlaying
        switch (np, model.status) {
        case let (np?, _):
            setText(title: np.track.title, subtitle: np.isAd ? "Ad" : np.track.artist)
        case (nil, .notPermitted):
            setText(title: "Turntable can't read \(model.appName)", subtitle: "Allow it in System Settings › Privacy & Security › Automation")
        case (nil, _):
            setText(title: nil, subtitle: nil)
        }
        setArtwork(np == nil ? nil : model.artwork)
        setPlaying(np?.state == .playing, animated: animated)
    }

    /// The window is only as big as the turntable.
    var recordRect: CGRect { bounds }
    var options: SceneOptions {
        get { SceneOptions() }
        set {}
    }
    var bottomInset: CGFloat {
        get { 0 }
        set {}
    }
    func showLyric(_ text: String?) {}
}
