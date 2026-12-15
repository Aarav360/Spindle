import Foundation

/// How the lyric line painted on the wall looks. The default is the original look: the
/// system serif, medium italic, centred, in a cream dimmed to the room's light, at 88%.
///
/// Saved as JSON. Every field is optional when reading, so older or partial settings fill
/// in from the default, and every value is clamped to its range.
public struct WallLyricStyle: Codable, Equatable, Sendable {
    public enum Font: Equatable, Hashable, Sendable {
        case classic, modern, rounded, typewriter
        /// An installed font family, by name.
        case family(String)

        /// Stored as `classic`, `modern`, `rounded`, `typewriter` or `family:<Name>`.
        public var code: String {
            switch self {
            case .classic: return "classic"
            case .modern: return "modern"
            case .rounded: return "rounded"
            case .typewriter: return "typewriter"
            case .family(let name): return "family:" + name
            }
        }

        /// Anything unknown is Classic.
        public init(code: String) {
            switch code {
            case "modern": self = .modern
            case "rounded": self = .rounded
            case "typewriter": self = .typewriter
            default:
                if code.hasPrefix("family:"), code.count > 7 {
                    self = .family(String(code.dropFirst(7)))
                } else {
                    self = .classic
                }
            }
        }

        public static let builtIn: [Font] = [.classic, .modern, .rounded, .typewriter]

        public var title: String {
            switch self {
            case .classic: return "Classic"
            case .modern: return "Modern"
            case .rounded: return "Rounded"
            case .typewriter: return "Typewriter"
            case .family(let name): return name
            }
        }
    }

    public enum Weight: String, Codable, CaseIterable, Sendable {
        case light, regular, medium, bold
        public var title: String { rawValue.capitalized }
    }

    public enum Shadow: String, Codable, CaseIterable, Sendable {
        case none, soft, glow
        public var title: String {
            switch self {
            case .none: return "None"
            case .soft: return "Soft shadow"
            case .glow: return "Glow"
            }
        }
    }

    public enum Alignment: String, Codable, CaseIterable, Sendable {
        case leading, center, trailing
        public var title: String {
            switch self {
            case .leading: return "Leading"
            case .center: return "Centre"
            case .trailing: return "Trailing"
            }
        }
    }

    /// A colour in sRGB, each part 0 to 1.
    public struct RGB: Codable, Equatable, Sendable {
        public var red: Double
        public var green: Double
        public var blue: Double

        public init(red: Double, green: Double, blue: Double) {
            self.red = Self.unit(red)
            self.green = Self.unit(green)
            self.blue = Self.unit(blue)
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(red: (try? c.decodeIfPresent(Double.self, forKey: .red)) ?? 1,
                      green: (try? c.decodeIfPresent(Double.self, forKey: .green)) ?? 1,
                      blue: (try? c.decodeIfPresent(Double.self, forKey: .blue)) ?? 1)
        }

        private static func unit(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 1 }
    }

    public var font: Font = .classic
    public var weight: Weight = .medium
    public var italic = true
    /// Scales the text, 0.6 to 1.6; long lines still shrink to fit two lines.
    public var size = 1.0
    /// `nil`: the room's own cream. A custom colour is dimmed by the room's light the same way.
    public var colour: RGB?
    /// Of the whole line, shadow included, 0.3 to 1.
    public var opacity = 0.88
    public var shadow: Shadow = .none
    /// How strong the shadow or glow is, 0 to 1.
    public var shadowStrength = 0.5
    public var alignment: Alignment = .center

    public static let `default` = WallLyricStyle()
    public static let sizeRange = 0.6...1.6
    public static let opacityRange = 0.3...1.0

    public init() {}

    /// The same style with every value inside its range.
    public var clamped: WallLyricStyle {
        var s = self
        s.size = Self.clamp(size, Self.sizeRange, otherwise: 1)
        s.opacity = Self.clamp(opacity, Self.opacityRange, otherwise: 0.88)
        s.shadowStrength = Self.clamp(shadowStrength, 0...1, otherwise: 0.5)
        if case .family(let name) = font, name.trimmingCharacters(in: .whitespaces).isEmpty { s.font = .classic }
        return s
    }

    static func clamp(_ v: Double, _ range: ClosedRange<Double>, otherwise: Double) -> Double {
        v.isFinite ? min(max(v, range.lowerBound), range.upperBound) : otherwise
    }

    private enum CodingKeys: String, CodingKey {
        case font, weight, italic, size, colour, opacity, shadow, shadowStrength, alignment
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.default
        // `try?` throughout: a value of the wrong type, or a choice this version doesn't know,
        // falls back to the default rather than losing the whole style.
        font = ((try? c.decodeIfPresent(String.self, forKey: .font)) ?? nil).map(Font.init(code:)) ?? d.font
        weight = ((try? c.decodeIfPresent(Weight.self, forKey: .weight)) ?? nil) ?? d.weight
        italic = ((try? c.decodeIfPresent(Bool.self, forKey: .italic)) ?? nil) ?? d.italic
        size = ((try? c.decodeIfPresent(Double.self, forKey: .size)) ?? nil) ?? d.size
        colour = (try? c.decodeIfPresent(RGB.self, forKey: .colour)) ?? nil
        opacity = ((try? c.decodeIfPresent(Double.self, forKey: .opacity)) ?? nil) ?? d.opacity
        shadow = ((try? c.decodeIfPresent(Shadow.self, forKey: .shadow)) ?? nil) ?? d.shadow
        shadowStrength = ((try? c.decodeIfPresent(Double.self, forKey: .shadowStrength)) ?? nil) ?? d.shadowStrength
        alignment = ((try? c.decodeIfPresent(Alignment.self, forKey: .alignment)) ?? nil) ?? d.alignment
        self = clamped
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(font.code, forKey: .font)
        try c.encode(weight, forKey: .weight)
        try c.encode(italic, forKey: .italic)
        try c.encode(size, forKey: .size)
        try c.encodeIfPresent(colour, forKey: .colour)
        try c.encode(opacity, forKey: .opacity)
        try c.encode(shadow, forKey: .shadow)
        try c.encode(shadowStrength, forKey: .shadowStrength)
        try c.encode(alignment, forKey: .alignment)
    }
}

/// What lyrics do while the music is paused, on the wall and as subtitles.
public struct PausedLyrics: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        /// The line stays as it is.
        case keep
        /// The line turns see-through.
        case dim
        /// The line fades away slowly.
        case fadeOut
        /// The line disappears at once.
        case hide
        /// The line is swapped for "❚❚ Paused", in the same style.
        case showPaused

        public var title: String {
            switch self {
            case .keep: return "Keep showing"
            case .dim: return "Dim"
            case .fadeOut: return "Fade out"
            case .hide: return "Hide"
            case .showPaused: return "Show \u{201C}Paused\u{201D}"
            }
        }

        /// How long the change takes once it starts, in seconds.
        public var fadeDuration: Double {
            switch self {
            case .keep, .showPaused: return 0
            case .dim: return 0.6
            case .fadeOut: return 1.5
            case .hide: return 0
            }
        }
    }

    public var mode: Mode = .keep
    /// For Dim: how much of its normal opacity the line keeps, 0.1 to 0.8.
    public var dimTo = 0.35
    /// How long a pause lasts before the change starts, in seconds.
    public var delay = 2.0

    public static let dimRange = 0.1...0.8
    /// The choices offered for `delay`.
    public static let delays: [Double] = [0, 2, 5, 15, 30]
    /// How long the line takes to come back when the music plays again.
    public static let returnDuration = 0.3
    public static let pausedText = "\u{275A}\u{275A} Paused"

    public init(mode: Mode = .keep, dimTo: Double = 0.35, delay: Double = 2) {
        self.mode = mode
        self.dimTo = WallLyricStyle.clamp(dimTo, Self.dimRange, otherwise: 0.35)
        self.delay = WallLyricStyle.clamp(delay, 0...60, otherwise: 2)
    }

    /// The line's opacity, given its normal opacity `base`, once the change has happened.
    /// "Show Paused" changes the words, not the opacity.
    public func opacity(base: Double, playing: Bool) -> Double {
        guard !playing else { return base }
        switch mode {
        case .keep, .showPaused: return base
        case .dim: return base * dimTo
        case .fadeOut, .hide: return 0
        }
    }

    private enum CodingKeys: String, CodingKey { case mode, dimTo, delay }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(mode: ((try? c.decodeIfPresent(Mode.self, forKey: .mode)) ?? nil) ?? .keep,
                  dimTo: ((try? c.decodeIfPresent(Double.self, forKey: .dimTo)) ?? nil) ?? 0.35,
                  delay: ((try? c.decodeIfPresent(Double.self, forKey: .delay)) ?? nil) ?? 2)
    }
}

/// Showing lyrics earlier or later than the player says, for songs whose timing is off.
public enum LyricsTiming {
    public static let range = -1.5...1.5
    /// Lines show this much early anyway, as the eye expects.
    public static let lead = 0.15

    /// `offset` kept in range and to a tenth of a second.
    public static func clamp(_ offset: Double) -> Double {
        (WallLyricStyle.clamp(offset, range, otherwise: 0) * 10).rounded() / 10
    }
}
