import CoreGraphics
import Foundation

/// Where everything on the placeholder turntable sits, as fractions of the plinth
/// height `s`. Origin is the plinth's bottom-left corner, y up (Core Animation on macOS).
public struct TurntableGeometry: Equatable, Sendable {
    public let plinth: CGSize
    public let recordCenter: CGPoint
    public let platterRadius: CGFloat
    public let recordRadius: CGFloat
    public let labelRadius: CGFloat
    public let pivot: CGPoint
    public let armLength: CGFloat
    /// Arm angles in radians, measured like `atan2` (0 = pointing right, counter-clockwise positive).
    public let restAngle: CGFloat
    public let playAngle: CGFloat

    /// 33⅓ revolutions per minute.
    public static let secondsPerRevolution: Double = 60 / (100.0 / 3)

    public init(height s: CGFloat) {
        plinth = CGSize(width: 1.3 * s, height: s)
        recordCenter = CGPoint(x: 0.56 * s, y: 0.5 * s)
        platterRadius = 0.43 * s
        recordRadius = 0.41 * s
        labelRadius = 0.14 * s
        pivot = CGPoint(x: 1.14 * s, y: 0.80 * s)
        armLength = 0.70 * s
        restAngle = -.pi / 2 + 0.06          // hanging down, just clear of the record
        playAngle = Self.angle(
            forStylusRadius: 0.37 * s,          // the outer grooves, where a side starts
            pivot: pivot, armLength: armLength, center: recordCenter, from: restAngle
        )
    }

    public func stylus(at angle: CGFloat) -> CGPoint {
        CGPoint(x: pivot.x + armLength * cos(angle), y: pivot.y + armLength * sin(angle))
    }

    public func distanceFromCenter(_ p: CGPoint) -> CGFloat {
        hypot(p.x - recordCenter.x, p.y - recordCenter.y)
    }

    /// The arm angle, swinging from `from` toward the record, at which the stylus is
    /// `radius` from the record's center. Bisection; the distance falls steadily as
    /// the arm swings toward the line from the pivot to the center.
    static func angle(forStylusRadius radius: CGFloat, pivot: CGPoint, armLength: CGFloat, center: CGPoint, from start: CGFloat) -> CGFloat {
        func distance(_ a: CGFloat) -> CGFloat {
            hypot(pivot.x + armLength * cos(a) - center.x, pivot.y + armLength * sin(a) - center.y)
        }
        var hi = start
        var lo = atan2(center.y - pivot.y, center.x - pivot.x)   // arm pointing at the center
        if lo > hi { lo -= 2 * .pi }
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if distance(mid) > radius { hi = mid } else { lo = mid }
        }
        return (lo + hi) / 2
    }
}
