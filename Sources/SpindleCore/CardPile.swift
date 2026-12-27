import CoreGraphics
import Foundation

extension SceneLayout {
    /// Where past song cards are tossed: flat on the console, right of the card stand.
    /// Lengths are metres in the scene, Z up, the camera looking toward +Y.
    public struct Pile: Codable, Sendable, Equatable {
        public struct Camera: Codable, Sendable, Equatable {
            public var location: [Double]
            public var target: [Double]
            /// Focal length and sensor width in millimetres. The sensor spans the image width.
            public var focal: Double
            public var sensorWidth: Double
        }

        /// The card in the stand: the middle of its front face, how far it leans back from
        /// upright in degrees, and its width and height.
        public struct Card: Codable, Sendable, Equatable {
            public var center: [Double]
            public var lean: Double
            public var size: [Double]
        }

        public var camera: Camera
        public var tableZ: Double
        public var card: Card
        /// x0, y0, x1, y1: every corner of a tossed card lands inside this.
        public var area: [Double]
        /// The middle of the pile, x and y.
        public var spot: [Double]
        /// Card stock lying flat over `lightArea` (x0, y0, x1, y1), seen from above with +Y up:
        /// how a card is lit wherever it lands.
        public var light: String
        public var lightArea: [Double]

        public var cardSize: CGSize { CGSize(width: card.size[0], height: card.size[1]) }

        /// How the card in the stand sits.
        public var standPose: CardPose {
            CardPose(center: SIMD3(card.center[0], card.center[1], card.center[2]), yaw: 0,
                     tilt: (90 - card.lean) * .pi / 180)
        }

        /// How a card lies on the pile.
        public func pose(of c: PileCard) -> CardPose {
            CardPose(center: SIMD3(c.x, c.y, tableZ + 0.0002), yaw: c.angle, tilt: 0)
        }
    }
}

/// A pinhole camera matching Blender's, mapping scene points to image pixels
/// (origin bottom left, as Core Animation has it).
public struct SceneCamera: Sendable {
    private let location: SIMD3<Double>
    private let right: SIMD3<Double>
    private let up: SIMD3<Double>
    private let forward: SIMD3<Double>
    private let scale: Double
    private let image: CGSize

    public init(_ c: SceneLayout.Pile.Camera, image: CGSize) {
        location = SIMD3(c.location[0], c.location[1], c.location[2])
        let target = SIMD3(c.target[0], c.target[1], c.target[2])
        forward = Self.normalized(target - location)
        // Blender's look-at keeps the camera level: its right is horizontal.
        right = Self.normalized(Self.cross(forward, SIMD3(0, 0, 1)))
        up = Self.cross(right, forward)
        scale = c.focal / c.sensorWidth
        self.image = image
    }

    public func project(_ p: SIMD3<Double>) -> CGPoint {
        let d = p - location
        let z = max((d * forward).sum(), 1e-6)
        let x = (d * right).sum() / z, y = (d * up).sum() / z
        let w = Double(image.width), h = Double(image.height)
        return CGPoint(x: (0.5 + scale * x) * w, y: 0.5 * h + scale * y * w)
    }

    static func cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }

    static func normalized(_ v: SIMD3<Double>) -> SIMD3<Double> {
        v / (v * v).sum().squareRoot()
    }
}

/// A card somewhere in the scene: where its middle is, which way it is turned (about the
/// vertical, radians, 0 facing the camera) and how far it is tipped up from lying flat
/// (radians, π/2 standing upright, facing the camera).
public struct CardPose: Equatable, Sendable {
    public var center: SIMD3<Double>
    public var yaw: Double
    public var tilt: Double

    public init(center: SIMD3<Double>, yaw: Double, tilt: Double) {
        self.center = center
        self.yaw = yaw
        self.tilt = tilt
    }

    /// A point on the card: `u` across from the left edge (-½) to the right (½), `v` up from
    /// the bottom edge (-½) to the top (½), for a card `size` across and high.
    public func point(_ u: Double, _ v: Double, size: CGSize) -> SIMD3<Double> {
        let (c, s) = (cos(yaw), sin(yaw))
        let across = SIMD3(c, s, 0) * (u * Double(size.width))
        let upward = SIMD3(-s * cos(tilt), c * cos(tilt), sin(tilt)) * (v * Double(size.height))
        return center + across + upward
    }

    /// The card's top-left, top-right, bottom-right and bottom-left corners as printed,
    /// for a card `size` across and high. Lying flat, its top edge is the far one.
    public func corners(size: CGSize) -> [SIMD3<Double>] {
        [point(-0.5, 0.5, size: size), point(0.5, 0.5, size: size), point(0.5, -0.5, size: size), point(-0.5, -0.5, size: size)]
    }
}

/// A card tossed onto the pile: what was printed on it and where it came to rest.
public struct PileCard: Codable, Equatable, Sendable, Identifiable {
    public var id: Int
    public var title: String
    public var artist: String
    /// Where its middle is on the console, metres.
    public var x: Double
    public var y: Double
    /// Which way it is turned, radians.
    public var angle: Double

    public init(id: Int, title: String, artist: String, x: Double, y: Double, angle: Double) {
        self.id = id
        self.title = title
        self.artist = artist
        self.x = x
        self.y = y
        self.angle = angle
    }
}

/// The song cards tossed aside as songs change, oldest (bottom) first. Each lands somewhere
/// random around the middle of the pile, turned a random way, so they build up untidily.
public struct CardPile: Codable, Equatable, Sendable {
    public private(set) var cards: [PileCard] = []
    private var nextID = 1
    /// Once the pile is this high, the bottom card goes.
    public static let limit = 24

    public init() {}

    /// Puts a card with this song on top, somewhere it fits in `pile.area`.
    @discardableResult
    public mutating func toss<R: RandomNumberGenerator>(title: String, artist: String, onto pile: SceneLayout.Pile,
                                                        using rng: inout R) -> PileCard {
        let (x, y, angle) = Self.place(on: pile, using: &rng)
        let card = PileCard(id: nextID, title: title, artist: artist, x: x, y: y, angle: angle)
        nextID += 1
        cards.append(card)
        if cards.count > Self.limit { cards.removeFirst(cards.count - Self.limit) }
        return card
    }

    public mutating func toss(title: String, artist: String, onto pile: SceneLayout.Pile) {
        var rng = SystemRandomNumberGenerator()
        toss(title: title, artist: artist, onto: pile, using: &rng)
    }

    public mutating func removeAll() { cards.removeAll() }

    /// A random resting place: scattered around `pile.spot`, mostly turned a little, now and
    /// then sideways or the other way round, with every corner inside `pile.area`.
    static func place<R: RandomNumberGenerator>(on pile: SceneLayout.Pile, using rng: inout R) -> (Double, Double, Double) {
        let spread = (x: 0.045, y: 0.03)
        for _ in 0..<60 {
            let (gx, gy) = gaussianPair(&rng)
            var angle = gaussianPair(&rng).0 * 0.6               // about ±35°
            angle = min(max(angle, -1.4), 1.4)
            if Double.random(in: 0..<1, using: &rng) < 0.2 { angle += .pi }   // landed the other way round
            let x = pile.spot[0] + gx * spread.x, y = pile.spot[1] + gy * spread.y
            if fits(x: x, y: y, angle: angle, on: pile) { return (x, y, angle) }
        }
        return (pile.spot[0], pile.spot[1], 0)
    }

    public static func fits(x: Double, y: Double, angle: Double, on pile: SceneLayout.Pile) -> Bool {
        let pose = CardPose(center: SIMD3(x, y, pile.tableZ), yaw: angle, tilt: 0)
        let a = pile.area
        return pose.corners(size: pile.cardSize).allSatisfy { $0.x >= a[0] && $0.y >= a[1] && $0.x <= a[2] && $0.y <= a[3] }
    }

    /// Two independent standard normal numbers (Box–Muller).
    private static func gaussianPair<R: RandomNumberGenerator>(_ rng: inout R) -> (Double, Double) {
        let u = Double.random(in: Double.ulpOfOne..<1, using: &rng), v = Double.random(in: 0..<1, using: &rng)
        let r = (-2 * log(u)).squareRoot()
        return (r * cos(2 * .pi * v), r * sin(2 * .pi * v))
    }
}
