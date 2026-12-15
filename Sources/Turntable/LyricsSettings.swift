import AppKit
import SwiftUI
import TurntableCore

/// Settings › Lyrics: whether and how lyrics show, their timing, what they do while paused,
/// and the look of the line painted on the wall, previewed on the scene's own wall.
struct LyricsPage: View {
    @Bindable var model: SettingsModel

    private static let sample = "Every word you say is a song I know by heart"

    /// Installed font families, for the font menu.
    @MainActor private static let families: [String] =
        NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }.sorted()

    var body: some View {
        VStack(spacing: 22) {
            previewStrip
            LyricPresetPicker(model: model)
            Card(title: "Show lyrics",
                 footer: "Lyrics come from LRCLIB (lrclib.net), a free, open lyrics database. Only the song's title, artist, album and length are sent, once per song, and only while lyrics are on.") {
                Row(symbol: "quote.bubble", tint: .pink, title: "Synced lyrics",
                    detail: "The line being sung, as the song plays.") {
                    Picker("", selection: $model.lyrics) {
                        ForEach(LyricsStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 250)
                }
                if model.lyrics == .wall && model.sceneFolder == "turntable-only" {
                    Note("There's no wall on your own wallpaper, so lyrics show as subtitles.")
                }
                Divider()
                Row(symbol: "metronome", tint: .orange, title: "Timing",
                    detail: "If lines come too soon or too late for a song, nudge them. \(timingText).") {
                    Slider(value: Binding(get: { model.lyricsOffset },
                                          set: { model.lyricsOffset = LyricsTiming.clamp($0) }),
                           in: LyricsTiming.range) {
                        EmptyView()
                    } minimumValueLabel: {
                        Text("Earlier").font(.caption)
                    } maximumValueLabel: {
                        Text("Later").font(.caption)
                    }
                    .frame(width: 230)
                }
            }
            pausedCard
            styleCard
        }
    }

    private var timingText: String {
        let o = model.lyricsOffset
        if abs(o) < 0.05 { return "On time now" }
        return String(format: "Now %.1f s %@", abs(o), o > 0 ? "later" : "earlier")
    }

    // MARK: - Preview

    @ViewBuilder
    private var previewStrip: some View {
        if let preview = model.preview {
            VStack(alignment: .leading, spacing: 6) {
                WallLyricPreview(preview: preview, text: model.currentLyric() ?? Self.sample, style: model.wallStyle)
                    .aspectRatio(CGFloat(preview.image.width) / CGFloat(preview.image.height), contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.25)))
                if model.previewElsewhere {
                    Note("Shown on the Listening Room's wall. Your own wallpaper has no wall, so lyrics show there as subtitles and this style isn't used.")
                } else if model.lyrics != .wall {
                    Note("The wall style shows when lyrics are On the Wall.")
                }
            }
        }
    }

    // MARK: - While paused

    private var pausedCard: some View {
        Card(title: "While paused", footer: "Also for subtitles. A quick stutter while a song loads or seeks never counts as a pause.") {
            Row(symbol: "pause.circle", tint: .indigo, title: "When the music pauses", detail: nil) {
                Picker("", selection: $model.paused.mode) {
                    ForEach(PausedLyrics.Mode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .frame(width: 200)
            }
            if model.paused.mode == .dim {
                Divider()
                Row(symbol: "circle.lefthalf.filled", tint: .gray, title: "Dim to",
                    detail: "\(Int((model.paused.dimTo * 100).rounded()))% of normal") {
                    Slider(value: $model.paused.dimTo, in: PausedLyrics.dimRange).frame(width: 230)
                }
            }
            if model.paused.mode != .keep {
                Divider()
                Row(symbol: "timer", tint: .teal, title: "After", detail: "How long a pause lasts before this happens.") {
                    Picker("", selection: $model.paused.delay) {
                        ForEach(PausedLyrics.delays, id: \.self) { d in
                            Text(d == 0 ? "At once" : "\(Int(d)) s").tag(d)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                }
            }
        }
    }

    // MARK: - Wall style

    private var styleCard: some View {
        Card(title: "On the wall", footer: "Long lines shrink to fit on two lines; a line too long even then is cut short with \u{201C}\u{2026}\u{201D}. Colours are dimmed by the room's light, so they look painted on.") {
            Row(symbol: "textformat", tint: .blue, title: "Font", detail: nil) {
                // Each font's name is written in that font, as a preview.
                FontMenu(items: fontMenuItems,
                         selection: Binding(get: { model.wallStyle.font.code },
                                            set: { model.wallStyle.font = WallLyricStyle.Font(code: $0) }))
                    .frame(width: 220)
            }
            Divider()
            Row(symbol: "bold", tint: .blue, title: "Weight", detail: nil) {
                Picker("", selection: $model.wallStyle.weight) {
                    ForEach(WallLyricStyle.Weight.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 260)
            }
            Divider()
            Row(symbol: "italic", tint: .blue, title: "Italic",
                detail: "Fonts without an italic are slanted instead.") {
                Toggle("", isOn: $model.wallStyle.italic).labelsHidden().toggleStyle(.switch)
            }
            Divider()
            sliderRow("textformat.size", .blue, "Size", value: $model.wallStyle.size, in: WallLyricStyle.sizeRange)
            Divider()
            Row(symbol: "paintpalette", tint: .orange, title: "Colour",
                detail: model.wallStyle.colour == nil ? "A cream that takes on the room's light." : nil) {
                HStack(spacing: 10) {
                    if model.wallStyle.colour != nil {
                        ColorPicker("", selection: customColour, supportsOpacity: false).labelsHidden()
                    }
                    Picker("", selection: matchesRoom) {
                        Text("Match the room").tag(true)
                        Text("Custom").tag(false)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                }
            }
            Divider()
            sliderRow("circle.dotted", .gray, "Opacity", value: $model.wallStyle.opacity, in: WallLyricStyle.opacityRange)
            Divider()
            Row(symbol: "shadow", tint: .purple, title: "Shadow", detail: nil) {
                Picker("", selection: $model.wallStyle.shadow) {
                    ForEach(WallLyricStyle.Shadow.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 260)
            }
            if model.wallStyle.shadow != .none {
                sliderRow("dial.medium", .purple, "Strength", value: $model.wallStyle.shadowStrength, in: 0...1)
            }
            Divider()
            Row(symbol: "text.aligncenter", tint: .teal, title: "Alignment", detail: nil) {
                Picker("", selection: $model.wallStyle.alignment) {
                    ForEach(WallLyricStyle.Alignment.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 230)
            }
            Divider()
            HStack {
                Spacer()
                Button("Reset to Default") { model.wallStyle = .default }
                    .disabled(model.wallStyle == .default)
            }
        }
    }

    /// The four built-in looks in their system designs, then every installed family.
    private var fontMenuItems: [FontMenuItem] {
        let builtIn = WallLyricStyle.Font.builtIn.map { font -> FontMenuItem in
            let design: NSFontDescriptor.SystemDesign = switch font {
            case .modern: .default
            case .rounded: .rounded
            case .typewriter: .monospaced
            default: .serif
            }
            return FontMenuItem(id: font.code, title: font.title, face: .design(design))
        }
        let families = fontFamilies.enumerated().map { i, name in
            FontMenuItem(id: WallLyricStyle.Font.family(name).code, title: name, face: .family(name), separatorBefore: i == 0)
        }
        return builtIn + families
    }

    /// The installed families, plus the chosen one if it has since been removed.
    private var fontFamilies: [String] {
        if case .family(let name) = model.wallStyle.font, !Self.families.contains(name) { return [name] + Self.families }
        return Self.families
    }

    private func sliderRow(_ symbol: String, _ tint: Color, _ title: String, value: Binding<Double>,
                           in range: ClosedRange<Double>) -> some View {
        Row(symbol: symbol, tint: tint, title: title, detail: "\(Int((value.wrappedValue * 100).rounded()))%") {
            Slider(value: value, in: range) { editing in
                if !editing { model.flushStyle() }
            }
            .frame(width: 230)
        }
    }

    private var matchesRoom: Binding<Bool> {
        Binding(get: { model.wallStyle.colour == nil },
                set: { model.wallStyle.colour = $0 ? nil : (model.wallStyle.colour ?? TextArt.roomInk) })
    }

    private var customColour: Binding<CGColor> {
        Binding(get: {
            let c = model.wallStyle.colour ?? TextArt.roomInk
            return CGColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1)
        }, set: { colour in
            guard let c = NSColor(cgColor: colour)?.usingColorSpace(.sRGB) else { return }
            model.wallStyle.colour = .init(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent)
        })
    }
}

/// The lyric on a scene's wall, in perspective, as the desktop will show it.
struct WallLyricPreview: NSViewRepresentable {
    var preview: WallPreview
    var text: String
    var style: WallLyricStyle

    func makeNSView(context: Context) -> WallLyricPreviewView { WallLyricPreviewView() }

    func updateNSView(_ view: WallLyricPreviewView, context: Context) {
        view.show(preview, text: text, style: style)
    }
}

final class WallLyricPreviewView: NSView {
    private let picture = CALayer()
    private let plane = CALayer()
    private let words = CALayer()
    private var corners: [CGPoint] = []
    private var drawn: (text: String, style: WallLyricStyle, light: CGFloat)?
    private var image: CGImage?

    init() {
        super.init(frame: .zero)
        layer = CALayer()       // layer-hosting
        wantsLayer = true
        layer?.masksToBounds = true
        picture.contentsGravity = .resize
        layer?.addSublayer(picture)
        plane.anchorPoint = .zero
        plane.bounds = CGRect(origin: .zero, size: PlateSceneView.wallSize)
        plane.position = .zero
        words.frame = plane.bounds
        words.contentsGravity = .resize
        plane.addSublayer(words)
        layer?.addSublayer(plane)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ preview: WallPreview, text: String, style: WallLyricStyle) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if image !== preview.image {
            image = preview.image
            picture.contents = preview.image
            corners = preview.corners
            needsLayout = true
        }
        if let d = drawn, d.text == text, d.style == style, d.light == preview.light {} else {
            drawn = (text, style, preview.light)
            words.contents = TextArt.wallLyric(text, size: PlateSceneView.wallSize, style: style, light: preview.light)
        }
        words.opacity = Float(style.opacity)
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.frame = bounds
        let size = PlateSceneView.wallSize
        let rect = [CGPoint(x: 0, y: size.height), CGPoint(x: size.width, y: size.height), CGPoint(x: size.width, y: 0), .zero]
        let onScreen = corners.map { CGPoint(x: $0.x * bounds.width, y: (1 - $0.y) * bounds.height) }
        if onScreen.count == 4, let h = Homography(from: rect, to: onScreen) {
            plane.transform = PlateSceneView.transform(h)
        }
        CATransaction.commit()
    }
}
