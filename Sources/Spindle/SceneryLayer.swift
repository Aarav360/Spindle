import AppKit
import QuartzCore
import SpindleCore

/// The view through a scene's window: a still sky with strips of scenery sliding past. Near
/// strips move faster than far ones and each is a different length, so the whole view takes
/// hours to come round again. Like the record's spin, Core Animation runs it: the app does no
/// work per frame. The train pulls away when the music plays and glides to a stop when it pauses.
@MainActor
final class SceneryLayer {
    /// In the scene's pixel coordinates.
    let layer = CALayer()
    private var strips: [MovingStrip] = []
    private var playing = false

    var lowPower = false { didSet { for s in strips { s.lowPower = lowPower } } }

    init?(assets: SceneAssets) {
        guard let scenery = assets.layout.scenery,
              let mask = SceneAssets.image(assets.base.appending(path: scenery.mask)),
              let still = SceneAssets.image(assets.base.appending(path: scenery.still), decodeNow: false) else { return nil }
        let rect = assets.layout.pixelRect(scenery.maskRect)
        layer.frame = rect
        let m = CALayer()
        m.frame = layer.bounds
        m.contents = mask
        layer.mask = m

        let size = CGSize(width: scenery.size[0], height: scenery.size[1])
        let from = [CGPoint(x: 0, y: size.height), CGPoint(x: size.width, y: size.height), CGPoint(x: size.width, y: 0), .zero]
        let to = scenery.corners.map(assets.layout.pixel).map { CGPoint(x: $0.x - rect.minX, y: $0.y - rect.minY) }
        let view = PlateSceneView.plane(mapping: from, to: to, size: size)
        view.contents = still
        view.contentsGravity = .resize
        for s in scenery.strips {
            guard let picture = SceneAssets.image(assets.base.appending(path: s.image), decodeNow: false) else { return nil }
            let strip = MovingStrip(picture, strip: s)
            view.addSublayer(strip.layer)
            strips.append(strip)
        }
        layer.addSublayer(view)
    }

    /// Joins the journey somewhere along the way, so it doesn't start from the same view every time.
    func startAnywhere() {
        for s in strips where !playing { s.place(at: -Double.random(in: 0..<s.length)) }
    }

    func setPlaying(_ playing: Bool, animated: Bool) {
        self.playing = playing
        for s in strips { s.setMoving(playing, animated: animated) }
    }
}

/// One strip of scenery, laid end to end with a copy of itself and moving left for ever.
@MainActor
private final class MovingStrip {
    let layer = CALayer()
    let length: Double
    private let speed: Double
    private var moving = false
    private var generation = 0
    private var ramp: (from: Double, to: Double, start: CFTimeInterval, duration: CFTimeInterval)?
    var lowPower = false {
        didSet {
            guard lowPower != oldValue, moving, ramp == nil else { return }
            startLoop(from: position)
        }
    }

    init(_ picture: CGImage, strip: SceneLayout.Scenery.Strip) {
        length = strip.width
        speed = strip.speed
        layer.anchorPoint = .zero
        layer.bounds = CGRect(x: 0, y: 0, width: 2 * length, height: strip.height)
        layer.position = CGPoint(x: 0, y: strip.y)
        for k in 0..<2 {
            let half = CALayer()
            half.frame = CGRect(x: Double(k) * length, y: 0, width: length, height: strip.height)
            half.contents = picture
            half.contentsGravity = .resize
            layer.addSublayer(half)
        }
    }

    /// Speeds up or slows down evenly, from wherever it is and however fast it is going.
    func setMoving(_ move: Bool, animated: Bool) {
        guard move != moving else { return }
        let now = currentSpeed()
        let x = position
        moving = move
        generation += 1
        let generation = self.generation
        layer.removeAnimation(forKey: "travel")
        ramp = nil
        let target: Double = move ? 1 : 0
        guard animated, abs(target - now) > 0.01 else {
            place(at: x)
            if move { startLoop(from: x) }
            return
        }
        let duration = (move ? 4.0 : 5.0) * abs(target - now)   // a train takes its time
        let average = (now + target) / 2
        let start = wrapped(x), end = start - speed * duration * average
        let a = CABasicAnimation(keyPath: "position.x")
        a.fromValue = start
        a.toValue = end
        a.duration = duration
        a.timingFunction = CAMediaTimingFunction(controlPoints: 1.0 / 3, Float(now / average / 3),
                                                 2.0 / 3, Float(1 - target / average / 3))
        a.preferredFrameRateRange = frameRate
        ramp = (now, target, layerTime(), duration)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == generation else { return }
                self.ramp = nil
                if move { self.startLoop(from: end) }
            }
        }
        layer.position.x = end
        layer.add(a, forKey: "travel")
        CATransaction.commit()
    }

    func place(at x: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.position.x = wrapped(x)
        CATransaction.commit()
    }

    private func startLoop(from x: Double) {
        let a = CABasicAnimation(keyPath: "position.x")
        a.fromValue = 0
        a.toValue = -length
        a.duration = length / speed
        a.timeOffset = -wrapped(x) / speed   // join the loop where the strip is now
        a.repeatCount = .infinity
        a.preferredFrameRateRange = frameRate
        place(at: x)
        layer.add(a, forKey: "travel")
    }

    private var frameRate: CAFrameRateRange {
        let fps: Float = lowPower ? 30 : 60
        return CAFrameRateRange(minimum: fps * 0.5, maximum: fps, preferred: fps)
    }

    private var position: Double { Double((layer.presentation() ?? layer).position.x) }

    /// The same view, with the strip at most one length along.
    private func wrapped(_ x: Double) -> Double {
        let r = x.truncatingRemainder(dividingBy: length)
        return r > 0 ? r - length : r
    }

    /// The layer's own clock, which stands still while the scene is frozen.
    private func layerTime() -> CFTimeInterval { layer.convertTime(CACurrentMediaTime(), from: nil) }

    private func currentSpeed() -> Double {
        guard let r = ramp else { return moving ? 1 : 0 }
        let f = min(1, max(0, (layerTime() - r.start) / r.duration))
        return r.from + (r.to - r.from) * f
    }
}
