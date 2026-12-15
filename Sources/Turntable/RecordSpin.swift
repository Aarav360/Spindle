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

    func setPlaying(_ playing: Bool, animated: Bool) {
        guard playing != isSpinning else { return }
        isSpinning = playing
        generation += 1
        let generation = self.generation
        let angle = currentAngle()
        let omega = 2 * Double.pi / TurntableGeometry.secondsPerRevolution
        layer.removeAnimation(forKey: "spin")

        guard animated else {
            setModelAngle(angle)
            if playing { startLoop(from: angle) }
            return
        }
        // Speed up (or slow down) over `ramp` seconds, covering half the angle a
        // full-speed record would, then (when playing) hand over to the endless loop.
        let ramp = playing ? 0.9 : 1.4
        let end = angle - CGFloat(omega * ramp / 2)    // negative: records turn clockwise
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = angle
        a.toValue = end
        a.duration = ramp
        a.timingFunction = CAMediaTimingFunction(name: playing ? .easeIn : .easeOut)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, playing, self.generation == generation else { return }
                self.startLoop(from: end)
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

    private func restartLoop() {
        generation += 1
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
