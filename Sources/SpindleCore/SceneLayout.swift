import CoreGraphics
import Foundation

/// Where everything is in a rendered scene, as written by `art/scene/build_scene.py --export`.
///
/// Points are image coordinates from 0 to 1 with the origin at the top left, as Blender
/// wrote them. Use the helpers to get pixel positions with the origin at the bottom left,
/// which is what Core Animation on macOS uses.
public struct SceneLayout: Codable, Sendable, Equatable {
    public struct Record: Codable, Sendable, Equatable {
        public var center: [Double]
        public var outline: [[Double]]
    }

    public struct Sleeve: Codable, Sendable, Equatable {
        public var name: String
        /// The cover's top-left, top-right, bottom-right and bottom-left corners.
        public var corners: [[Double]]
        public var mask: String
        /// Pixels: x, y, width, height, origin top left.
        public var maskRect: [Int]
    }

    public struct Arm: Codable, Sendable, Equatable {
        public struct Frame: Codable, Sendable, Equatable {
            public var file: String
            public var angle: Double
        }
        /// Pixels: x, y, width, height, origin top left. Every frame fills this rectangle.
        public var rect: [Int]
        public var frames: [Frame]
        public var restAngle: Double
        public var startAngle: Double
        public var endAngle: Double
    }

    /// What the song card is made to look like.
    public enum CardStyle: String, Codable, Sendable {
        case plain
        /// A train ticket, with a stub on the right that tears off.
        case ticket
        /// A plant label: a plate for the words, on a stake that goes into the soil.
        case plant
    }

    /// A window with the view going by outside: a still picture, and strips sliding past in front
    /// of it, each joined end to end. Lengths are in the view's own pixels, origin bottom left.
    public struct Scenery: Codable, Sendable, Equatable {
        public struct Strip: Codable, Sendable, Equatable {
            public var image: String
            /// The strip's bottom edge.
            public var y: Double
            /// How long the strip is before it starts again, and how tall.
            public var width: Double
            public var height: Double
            /// How far it moves to the left in a second.
            public var speed: Double
        }
        /// The view's top-left, top-right, bottom-right and bottom-left corners.
        public var corners: [[Double]]
        /// The part of the view seen through the window.
        public var mask: String
        /// Pixels: x, y, width, height, origin top left.
        public var maskRect: [Int]
        public var size: [Double]
        public var still: String
        /// Far to near.
        public var strips: [Strip]
    }

    /// Curtains over the window, as pictures laid over the plate and the view. Drawn back, they
    /// are part of the plate.
    public struct Curtains: Codable, Sendable, Equatable {
        /// Pixels: x, y, width, height, origin top left. Every picture fills this rectangle.
        public var rect: [Int]
        /// Drawing closed, evenly spaced; the last is fully closed. Small, for while they move.
        public var frames: [String]
        /// Fully closed, at full size.
        public var closed: String
    }

    /// A whole day passing outside (`DayClock`): the room lit by one thing at a time, which the app
    /// adds up for the hour. The plate shows the scene as it is with the day standing still.
    public struct Day: Codable, Sendable, Equatable {
        public struct Layer: Codable, Sendable, Equatable {
            public var file: String
            /// What the light was multiplied by before it was stored.
            public var gain: Double
        }
        /// The average light one part of the picture gets from each layer: linear red, green, blue.
        public struct Place: Codable, Sendable, Equatable {
            public var lamps, left, right, dome, window: [Double]
        }
        /// `lamps`, `left`, `right`, `dome` and `window`.
        public var layers: [String: Layer]
        /// Where song cards lie, and where lyrics go.
        public var table, wall: Place
        /// Like the pile's own light, at noon.
        public var pileLight: String
        /// The tonearm at noon, frame for frame.
        public var arm: [String]
        /// Small square pictures of the scene at every half hour from midnight, side by side, for Settings.
        public var hours: String?
    }

    public var version: Int
    public var image: [Int]
    public var plate: String
    public var record: Record
    /// The label as a square in the record's plane: art top-left, top-right, bottom-right, bottom-left.
    public var label: [[Double]]
    public var secondsPerRevolution: Double
    public var sleeves: [Sleeve]
    public var arm: Arm
    public var placeholderCovers: [String: String]
    /// The card the song title is printed on; `nil` if the scene has none or it is out of shot.
    public var card: Sleeve?
    /// How the card is printed; `nil` is `.plain`.
    public var cardStyle: CardStyle?
    /// The card's shape, as points from 0 to 1 with the origin at its bottom left; `nil`: a rectangle.
    public var cardOutline: [[Double]]?
    /// Where lyrics are painted on the wall: top-left, top-right, bottom-right, bottom-left.
    public var wall: [[Double]]?
    /// Wallpaper mode: the plate covers only this rectangle (pixels, origin top left) and is
    /// transparent, so the user's wallpaper shows around it. `nil`: the plate fills the image.
    public var plateRect: [Int]?
    /// A window with a moving view; `nil` if the scene has none.
    public var scenery: Scenery?
    /// Curtains that close when the music pauses; `nil` if the scene has none.
    public var curtains: Curtains?
    /// A day passing outside; `nil` if the scene has none.
    public var day: Day?
    /// Where past song cards are tossed; `nil` if the scene has no card.
    public var pile: Pile?

    public var size: CGSize { CGSize(width: image[0], height: image[1]) }

    /// A layout point in pixels, origin bottom left.
    public func pixel(_ p: [Double]) -> CGPoint {
        CGPoint(x: p[0] * size.width, y: (1 - p[1]) * size.height)
    }

    /// A layout rectangle (pixels, origin top left) with the origin moved to the bottom left.
    public func pixelRect(_ r: [Int]) -> CGRect {
        CGRect(x: r[0], y: image[1] - r[1] - r[3], width: r[2], height: r[3])
    }

    /// The box around the record, in pixels, origin bottom left.
    public var recordRect: CGRect {
        let pts = record.outline.map(pixel)
        let xs = pts.map(\.x), ys = pts.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// Where the plate goes, in pixels, origin bottom left.
    public var plateFrame: CGRect {
        plateRect.map(pixelRect) ?? CGRect(origin: .zero, size: size)
    }

    public static func load(from url: URL) throws -> SceneLayout {
        try JSONDecoder().decode(SceneLayout.self, from: Data(contentsOf: url))
    }
}

/// A plane-to-plane perspective mapping, from four point pairs. Used to lay flat
/// album art onto a sleeve or the record label as the camera sees it.
public struct Homography: Equatable, Sendable {
    /// Row-major 3×3 matrix; the last entry is 1.
    public let m: [Double]

    /// Maps each `from` point onto the matching `to` point. `nil` if three of the points line up.
    public init?(from: [CGPoint], to: [CGPoint]) {
        guard from.count == 4, to.count == 4 else { return nil }
        // Eight equations in h11...h32 (h33 = 1):
        //   h11 x + h12 y + h13 - h31 x u - h32 y u = u
        //   h21 x + h22 y + h23 - h31 x v - h32 y v = v
        var a = [[Double]]()
        for (p, q) in zip(from, to) {
            let (x, y, u, v) = (Double(p.x), Double(p.y), Double(q.x), Double(q.y))
            a.append([x, y, 1, 0, 0, 0, -x * u, -y * u, u])
            a.append([0, 0, 0, x, y, 1, -x * v, -y * v, v])
        }
        guard let h = Self.solve(a) else { return nil }
        m = h + [1]
    }

    public func apply(_ p: CGPoint) -> CGPoint {
        let (x, y) = (Double(p.x), Double(p.y))
        let w = m[6] * x + m[7] * y + m[8]
        return CGPoint(x: (m[0] * x + m[1] * y + m[2]) / w, y: (m[3] * x + m[4] * y + m[5]) / w)
    }

    /// Gaussian elimination with partial pivoting on an n × (n+1) augmented matrix.
    private static func solve(_ input: [[Double]]) -> [Double]? {
        var a = input
        let n = a.count
        for col in 0..<n {
            guard let pivot = (col..<n).max(by: { abs(a[$0][col]) < abs(a[$1][col]) }),
                  abs(a[pivot][col]) > 1e-12 else { return nil }
            a.swapAt(col, pivot)
            for row in 0..<n where row != col {
                let f = a[row][col] / a[col][col]
                if f == 0 { continue }
                for k in col...n { a[row][k] -= f * a[col][k] }
            }
        }
        return (0..<n).map { a[$0][n] / a[$0][$0] }
    }
}

/// Which pre-rendered tonearm frame to show.
public struct ArmPlan: Equatable, Sendable {
    /// Arm angle in each frame, in degrees (the rest first, swinging toward the spindle).
    public let angles: [Double]
    public let restAngle: Double
    public let startAngle: Double
    public let endAngle: Double

    public init(_ arm: SceneLayout.Arm) {
        angles = arm.frames.map(\.angle)
        restAngle = arm.restAngle
        startAngle = arm.startAngle
        endAngle = arm.endAngle
    }

    public init(angles: [Double], restAngle: Double, startAngle: Double, endAngle: Double) {
        self.angles = angles
        self.restAngle = restAngle
        self.startAngle = startAngle
        self.endAngle = endAngle
    }

    public var restIndex: Int { frameIndex(for: restAngle) }

    /// The frame nearest to `angle`.
    public func frameIndex(for angle: Double) -> Int {
        angles.indices.min(by: { abs(angles[$0] - angle) < abs(angles[$1] - angle) }) ?? 0
    }

    /// Where the stylus sits `progress` (0 to 1) of the way through a song. A song
    /// plays across the whole side, from the lead-in to the run-out.
    public func angle(progress: Double) -> Double {
        let p = min(max(progress.isFinite ? progress : 0, 0), 1)
        return startAngle + (endAngle - startAngle) * p
    }

    public func frameIndex(progress: Double) -> Int {
        frameIndex(for: angle(progress: progress))
    }
}

/// How the arm moves toward where it should be, one tick at a time: fast while it's far
/// off, easing off as it closes in, never past the target, then locked on.
/// Positions are the arm's angle in degrees; speeds are degrees per second.
public enum ArmChase {
    /// The fastest the arm swings: rest to the lead-in (about 24°) in under a second.
    public static let topSpeed = 45.0
    /// How quickly it can get up to speed, degrees per second per second.
    public static let acceleration = 220.0
    /// Near the target the speed is at most this times the distance left: an easing-off that
    /// starts about three degrees out.
    public static let braking = 14.0
    /// Closer than this, it is on target.
    public static let lock = 0.03

    /// One tick of `dt` seconds from `position` moving at `velocity`, toward `target`.
    /// Returns the new position and velocity; on arrival the position is exactly `target`
    /// and the velocity 0.
    public static func step(position: Double, velocity: Double, target: Double, dt: Double) -> (position: Double, velocity: Double) {
        let gap = target - position
        guard abs(gap) > lock, dt > 0 else { return (target, 0) }
        let direction: Double = gap > 0 ? 1 : -1
        // Speed toward the target; moving away (the target just changed sides) counts as 0.
        let speed = max(velocity * direction, 0)
        let wanted = min(topSpeed, braking * abs(gap))
        let next = min(speed + acceleration * dt, wanted)   // speeds up gradually, brakes at once
        let move = min(next * dt, abs(gap))
        let p = position + direction * move
        if abs(target - p) <= lock { return (target, 0) }
        return (p, direction * next)
    }
}

/// How the curtains move toward open (0) or closed (1), one tick at a time. They are heavy: they
/// gather speed, slow to a stop as they arrive, and sent back part way they slow down first and
/// then turn round, without a jump. Speeds are in sweeps per second.
public enum CurtainSweep {
    struct Pace { let topSpeed, acceleration, braking: Double }
    /// A full sweep takes about two and a half seconds to close and a little less to open.
    static let closing = Pace(topSpeed: 0.52, acceleration: 1.3, braking: 0.65)
    static let opening = Pace(topSpeed: 0.62, acceleration: 1.7, braking: 0.85)
    /// How hard they stop when sent back the other way.
    static let turning = 3.0
    static let lock = 0.002

    public static func step(position: Double, velocity: Double, target: Double, dt: Double) -> (position: Double, velocity: Double) {
        let gap = target - position
        let direction: Double = gap >= 0 ? 1 : -1
        let pace = target > 0.5 ? closing : opening
        let speed = velocity * direction   // toward the target; negative while still going the wrong way
        guard dt > 0 else { return (position, velocity) }
        if speed < 0 {
            let slowed = min(speed + turning * dt, 0)
            let p = position + direction * slowed * dt
            // Drawn right back or shut, they can go no further.
            if p <= 0 || p >= 1 { return (min(max(p, 0), 1), 0) }
            return (p, direction * slowed)
        }
        if abs(gap) <= lock { return (target, 0) }
        // The fastest they can go and still stop in the distance left, but never quite still.
        let wanted = min(pace.topSpeed, max((2 * pace.braking * abs(gap)).squareRoot(), 0.03))
        let next = min(speed + pace.acceleration * dt, wanted)
        let move = min(next * dt, abs(gap))
        let p = position + direction * move
        return abs(target - p) <= lock ? (target, 0) : (p, direction * next)
    }
}
