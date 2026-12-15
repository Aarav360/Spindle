import Foundation

/// A ready-made look for the wall lyric, offered as a one-click choice in Settings › Lyrics.
/// Choosing one sets every style setting; changing any of them afterwards makes it the
/// user's own style. The first preset is the default look.
public struct WallLyricPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    public let style: WallLyricStyle

    public static let all: [WallLyricPreset] = [classic, gallery, neon, typewriter, poster]

    /// The original look: a cream serif in italics, dimmed to the room's light.
    public static let classic = WallLyricPreset(
        id: "classic", name: "Classic", detail: "Cream serif, painted on",
        style: .default)

    /// A quiet caption: light sans-serif set to the left, a soft shadow lifting it off the wall.
    public static let gallery = WallLyricPreset(
        id: "gallery", name: "Gallery", detail: "Light sans, set left",
        style: make(font: .modern, weight: .light, italic: false, size: 0.85, colour: nil,
                    opacity: 0.92, shadow: .soft, shadowStrength: 0.45, alignment: .leading))

    /// A pink neon sign: rounded letters, fully bright, with a strong glow.
    public static let neon = WallLyricPreset(
        id: "neon", name: "Neon", detail: "Pink tube, glowing",
        style: make(font: .rounded, weight: .medium, italic: false, size: 1.1,
                    colour: .init(red: 1.0, green: 0.22, blue: 0.6),
                    opacity: 1.0, shadow: .glow, shadowStrength: 0.5, alignment: .center))

    /// Liner notes: small typewriter text in warm paper white, set to the right.
    public static let typewriter = WallLyricPreset(
        id: "typewriter", name: "Liner Notes", detail: "Typewriter, set right",
        style: make(font: .typewriter, weight: .regular, italic: false, size: 0.75,
                    colour: .init(red: 0.98, green: 0.95, blue: 0.88),
                    opacity: 0.9, shadow: .soft, shadowStrength: 0.45, alignment: .trailing))

    /// A gig poster: big bold letters in amber, with a firm shadow.
    public static let poster = WallLyricPreset(
        id: "poster", name: "Poster", detail: "Big, bold amber",
        style: make(font: .modern, weight: .bold, italic: false, size: 1.35,
                    colour: .init(red: 1.0, green: 0.76, blue: 0.32),
                    opacity: 0.95, shadow: .soft, shadowStrength: 0.7, alignment: .center))

    /// The preset whose style is exactly `style`, if any.
    public static func matching(_ style: WallLyricStyle) -> WallLyricPreset? {
        all.first { $0.style == style }
    }

    private static func make(font: WallLyricStyle.Font, weight: WallLyricStyle.Weight, italic: Bool, size: Double,
                             colour: WallLyricStyle.RGB?, opacity: Double, shadow: WallLyricStyle.Shadow,
                             shadowStrength: Double, alignment: WallLyricStyle.Alignment) -> WallLyricStyle {
        var s = WallLyricStyle()
        s.font = font
        s.weight = weight
        s.italic = italic
        s.size = size
        s.colour = colour
        s.opacity = opacity
        s.shadow = shadow
        s.shadowStrength = shadowStrength
        s.alignment = alignment
        return s
    }
}
