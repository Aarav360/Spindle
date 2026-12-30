import Foundation

/// A whole day squeezed into ten minutes: which hour it is, and what the sun, the moon and the sky
/// are doing then. Sunrise and sunset take more than their share of the loop, since they are the
/// parts worth watching; the middle of the day and the night go by faster.
public enum DayClock {
    /// Seconds for one whole day.
    public static let loop = 600.0
    /// Where the day begins when a scene first shows: just as the sun goes down.
    public static let start = 50.0

    /// Seconds into the loop, and the hour then. Hours run on past midnight (28.3 is 4:18 am).
    static let pace: [(second: Double, hour: Double)] = [(0, 17), (120, 19.2), (150, 20.2), (285, 28.3), (420, 32), (600, 41)]

    /// The hour, 0 to 24, `second` seconds into the loop. Any number of loops is fine.
    public static func hour(at second: Double) -> Double {
        var s = second.truncatingRemainder(dividingBy: loop)
        if s < 0 { s += loop }
        for (a, b) in zip(pace, pace.dropFirst()) where s <= b.second {
            return (a.hour + (b.hour - a.hour) * (s - a.second) / (b.second - a.second)).truncatingRemainder(dividingBy: 24)
        }
        return pace[0].hour
    }

    /// Seconds into the loop at which it is `hour`.
    public static func second(atHour hour: Double) -> Double {
        var h = hour.truncatingRemainder(dividingBy: 24)
        if h < 0 { h += 24 }
        if h < pace[0].hour { h += 24 }
        for (a, b) in zip(pace, pace.dropFirst()) where h <= b.hour {
            return (a.second + (b.second - a.second) * (h - a.hour) / (b.hour - a.hour)).truncatingRemainder(dividingBy: loop)
        }
        return 0
    }
}

/// What time it is outside a scene with a moving day.
public enum SkyTime: Equatable, Sendable {
    /// A whole day every ten minutes, while the music plays. The hour is where to start, if not at sunset.
    case cycle(from: Double? = nil)
    /// The same time as the Mac's clock.
    case clock
    /// Always this hour, 0 to 24.
    case fixed(Double)

    /// The hour, 0 to 24, on the Mac's clock at `date`.
    public static func hour(of date: Date, calendar: Calendar = .autoupdatingCurrent) -> Double {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60 + Double(c.second ?? 0) / 3600
    }
}

/// The light at one moment of the day. Colours are linear.
public struct DayLight: Sendable, Equatable {
    public var hour: Double
    /// The sky's colour high up, halfway and at the horizon.
    public var top, mid, low: SIMD3<Double>
    /// Where the sun and moon are, as fractions of the picture, origin top left. They are below the
    /// trees when they are not up.
    public var sun, moon: SIMD2<Double>
    /// The sunlight's colour, fading to nothing as the sun goes down.
    public var sunColour: SIMD3<Double>
    /// The colour of the light from the whole sky.
    public var skyColour: SIMD3<Double>
    /// How much of the room's lamps, of the sun from the left and right, and of skylight there is.
    public var lamps, left, right, dome: Double
    /// 0 at night to 1 in the day: a crisper, more colourful picture in daylight.
    public var look: Double
    /// How far it is into the day, 0 at night to 1, as the sky counts it.
    public var day: Double

    /// Hour, then the sky's colour high up, halfway and at the horizon (sRGB).
    private static let keys: [(hour: Double, top: Int, mid: Int, low: Int)] = [
        (0, 0x060a1c, 0x0d1638, 0x1b2850), (4.3, 0x0a1130, 0x1a2654, 0x37406e), (5.6, 0x25356e, 0xb0567e, 0xff8a50),
        (6.5, 0x3f62a8, 0xf08c84, 0xffb45c), (8, 0x3f86cf, 0x9cc6e6, 0xfbe3bd), (12, 0x2a78d2, 0x68aeec, 0xc8e5fa),
        (16, 0x3a82cc, 0x93bfe4, 0xf6e2ba), (17.6, 0x3d56a0, 0xf08a70, 0xffb04a), (18.6, 0x26357a, 0xb04c78, 0xff8038),
        (19.6, 0x121b48, 0x54407c, 0xc8606c), (21, 0x080d26, 0x121c46, 0x25305c), (24, 0x060a1c, 0x0d1638, 0x1b2850)]

    private static func linear(_ hex: Int) -> SIMD3<Double> {
        func part(_ shift: Int) -> Double { pow(Double((hex >> shift) & 255) / 255, 2.2) }
        return SIMD3(part(16), part(8), part(0))
    }

    private static func ramp(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// A half circle from the left to the right, each end halfway between the picture's edge and a quarter in.
    private static func place(_ angle: Double) -> SIMD2<Double> {
        SIMD2(0.4925 - 0.3025 * cos(angle), 0.455 - 0.375 * sin(angle))
    }

    public init(hour: Double) {
        self.hour = hour
        let i = Self.keys.dropFirst().firstIndex { hour <= $0.hour } ?? Self.keys.count - 1
        let a = Self.keys[i - 1], b = Self.keys[i], f = (hour - a.hour) / (b.hour - a.hour)
        func blend(_ p: Int, _ q: Int) -> SIMD3<Double> {
            let from = Self.linear(p)
            return from + (Self.linear(q) - from) * f
        }
        top = blend(a.top, b.top)
        mid = blend(a.mid, b.mid)
        low = blend(a.low, b.low)

        let angle = (hour - 6) / 12 * .pi          // 0 at sunrise, π at sunset
        let height = sin(angle), across = cos(angle)
        sun = Self.place(angle)
        moon = Self.place(angle + .pi)
        let high = Self.ramp(0, 0.55, height)      // red near the horizon, nearly white above
        let up = height > -0.06 ? Self.ramp(-0.06, 0.22, height) : 0
        sunColour = SIMD3(1, 0.42 + 0.52 * high, 0.13 + 0.72 * high) * up
        let sky = mid * 0.75 + top * 0.4
        skyColour = sky / sky.max() * 0.55 + 0.45
        let daylight = Self.ramp(-0.18, 0.5, height)
        lamps = 0.06 + 0.94 * (1 - Self.ramp(0.02, 0.42, height))
        left = 20 * (0.5 + 0.5 * across)
        right = 15.5 * (0.5 - 0.5 * across)
        dome = 0.08 + 0.52 * daylight
        look = Self.ramp(-0.1, 0.4, height)
        day = Self.ramp(5.2, 7.5, hour) * (1 - Self.ramp(17, 19.4, hour))
    }

    /// How bright a part of the room looks on screen, 0 to 1, given how bright each light layer is there.
    public func brightness(of place: SceneLayout.Day.Place) -> Double {
        func c(_ v: [Double]) -> SIMD3<Double> { SIMD3(v[0], v[1], v[2]) }
        // Behind the plants and the fogged pane the sky is one soft colour.
        let haze = (low + (mid - low) * 0.45) * (0.28 + 0.42 * day)
        var light = c(place.lamps) * lamps + c(place.window) * haze
        light += c(place.left) * sunColour * left + c(place.right) * sunColour * right + c(place.dome) * skyColour * dome
        let y = (light * SIMD3(0.2126, 0.7152, 0.0722)).sum() * 0.933
        return pow(y / (y + 0.55) * 1.35, 1 / 2.2).clamped01
    }

    /// How far things drawn over the room should go from their night picture (0) to their noon one (1).
    public func daylight(on place: SceneLayout.Day.Place) -> Double {
        let night = DayLight(hour: 0).brightness(of: place), noon = DayLight(hour: 12).brightness(of: place)
        guard noon > night else { return 0 }
        // Held back by `look` while the sun is low: noon's white light would stand out in an orange room.
        return ((brightness(of: place) - night) / (noon - night)).clamped01 * look
    }
}

private extension Double {
    var clamped01: Double { min(max(self, 0), 1) }
}
