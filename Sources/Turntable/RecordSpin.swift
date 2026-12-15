import QuartzCore
import TurntableCore

/// Spins a layer like a record: a short spin-up, then one endless Core Animation
/// rotation that the window server runs, so the app does no work per frame.
@MainActor
final class RecordSpin {
    let layer: CALayer
    private(set) var isSpinning = false
    private var generation = 0
    var lowPower = false { didSet { if lowPower != oldValue, isSpinning { restartLoop() } } }

    init(layer: CALayer) {
        self.layer = layer
    }

    /// The ramp in progress: speeds as a fraction of full speed, and when it began.
    private var ramp: (from: Double, to: Double, start: CFTimeInterval, duration: CFTimeInterval)?

    /// How fast the record turns right now, as a fraction of full speed.
    private func currentSpeed() -> Double {
        guard let r = ramp else { return isSpinning ? 1 : 0 }
        let f = min(1, max(0, (layerTime() - r.start) / r.duration))
        return r.from + (r.to - r.from) * f
    }

    func setPlaying(_ playing: Bool, animated: Bool) {
        guard playing != isSpinning else { return }
        let speed = currentSpeed()   // before isSpinning changes: a reversal starts from here
        isSpinning = playing
        generation += 1
        let generation = self.generation
        let angle = currentAngle()
        let omega = 2 * Double.pi / TurntableGeometry.secondsPerRevolution
        layer.removeAnimation(forKey: "spin")
        ramp = nil

        let target: Double = playing ? 1 : 0
        guard animated, abs(target - speed) > 0.01 else {
            setModelAngle(angle)
            if playing { startLoop(from: angle) }
            return
        }
        // Change speed evenly, from wherever it is now: a full start takes 0.9 s and a full
        // stop 1.4 s, and pressing play halfway through a stop turns it round smoothly.
        let duration = (playing ? 0.9 : 1.4) * abs(target - speed)
        let average = (speed + target) / 2
        let end = angle - CGFloat(omega * duration * average)   // negative: records turn clockwise
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = angle
        a.toValue = end
        a.duration = duration
        // Constant acceleration: the curve's slope is the speed relative to the average.
        a.timingFunction = CAMediaTimingFunction(controlPoints: 1.0 / 3, Float(speed / average / 3),
                                                 2.0 / 3, Float(1 - target / average / 3))
        ramp = (speed, target, layerTime(), duration)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == generation else { return }
                self.ramp = nil
                if playing { self.startLoop(from: end) }
            }
        }
        setModelAngle(end)
        layer.add(a, forKey: "spin")
        CATransaction.commit()
    }

    private func startLoop(from angle: CGFloat) {
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = angle
        a.toValue = angle - 2 * .pi
        a.duration = TurntableGeometry.secondsPerRevolution
        a.repeatCount = .infinity
        // A record turns 6.7° per frame at 30 fps: smooth enough, and half the frames of 60 Hz.
        let fps: Float = lowPower ? 20 : 30
        a.preferredFrameRateRange = CAFrameRateRange(minimum: fps * 0.8, maximum: fps, preferred: fps)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setModelAngle(angle)
        layer.add(a, forKey: "spin")
        CATransaction.commit()
    }

    /// The layer's own clock, which stands still while the scene is frozen.
    private func layerTime() -> CFTimeInterval { layer.convertTime(CACurrentMediaTime(), from: nil) }

    private func restartLoop() {
        generation += 1
        ramp = nil
        let angle = currentAngle()
        layer.removeAnimation(forKey: "spin")
        startLoop(from: angle)
    }

    private func currentAngle() -> CGFloat {
        let t = (layer.presentation() ?? layer).transform
        return atan2(t.m12, t.m11)
    }

    private func setModelAngle(_ angle: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
        CATransaction.commit()
    }

    /// Stop (or restart) every animation under `root`, keeping each exactly where it is.
    static func setFrozen(_ frozen: Bool, root: CALayer) {
        if frozen {
            let now = root.convertTime(CACurrentMediaTime(), from: nil)
            root.speed = 0
            root.timeOffset = now
        } else {
            let pausedAt = root.timeOffset
            root.speed = 1
            root.timeOffset = 0
            root.beginTime = 0
            root.beginTime = root.convertTime(CACurrentMediaTime(), from: nil) - pausedAt
        }
    }
}
