import AppKit
import SpindleCore

/// Draws text into images for layers: the song card, wall lyrics and subtitles.
/// Images are only made when the text changes, so nothing is drawn while a song plays.
@MainActor
enum TextArt {
    static func serif(_ size: CGFloat, weight: NSFont.Weight = .regular, italic: Bool = false) -> NSFont {
        var d = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor
        d = d.withDesign(.serif) ?? d
        if italic { d = d.withSymbolicTraits(.italic) }
        return NSFont(descriptor: d, size: size) ?? .systemFont(ofSize: size)
    }

    static func paragraph(_ alignment: NSTextAlignment, lines: Int = 0) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.alignment = alignment
        p.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
        p.lineHeightMultiple = 0.95
        return p
    }

    /// The largest size from `largest` down to `smallest` at which `text` fits `width` in at most
    /// `lines` lines without breaking a word; `smallest` if nothing larger does.
    static func fittingSize(_ text: String, width: CGFloat, lines: Int, largest: CGFloat, smallest: CGFloat,
                            font: (CGFloat) -> NSFont) -> CGFloat {
        fittingSize(text, width: width, lines: lines, largest: largest, smallest: smallest) {
            [.font: font($0), .paragraphStyle: paragraph(.center)]
        }
    }

    /// The same, measuring the text with exactly the attributes it is drawn with.
    static func fittingSize(_ text: String, width: CGFloat, lines: Int, largest: CGFloat, smallest: CGFloat,
                            attributes: (CGFloat) -> [NSAttributedString.Key: Any]) -> CGFloat {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var size = largest
        while size > smallest {
            let a = attributes(size)
            if fits(text, words: words, width: width, lines: lines, attributes: a) { return size }
            size -= max(0.5, largest * 0.04)
        }
        return smallest
    }

    private static func fits(_ text: String, words: [String], width: CGFloat, lines: Int,
                             attributes a: [NSAttributedString.Key: Any]) -> Bool {
        guard let f = a[.font] as? NSFont else { return true }
        let widest = words.map { ($0 as NSString).size(withAttributes: a).width }.max() ?? 0
        let height = NSAttributedString(string: text, attributes: a)
            .boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                          options: [.usesLineFragmentOrigin, .usesFontLeading]).height
        return widest <= width && height <= lineHeight(f) * CGFloat(lines) + 1
    }

    /// One line of text in `font`, with the paragraph style's 0.95 line height.
    static func lineHeight(_ font: NSFont) -> CGFloat {
        NSLayoutManager().defaultLineHeight(for: font) * 0.95
    }

    /// Text laid out in `size` (pixels), on `background` (or transparent), centred vertically.
    static func image(_ text: NSAttributedString, size: CGSize, inset: CGFloat, background: CGColor?,
                      maxLines: Int = 0, lineHeight: CGFloat = 0, effect: LyricEffect? = nil) -> CGImage? {
        let w = Int(size.width), h = Int(size.height)
        guard w > 0, h > 0, let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        if let background {
            ctx.setFillColor(background)
            ctx.fill(CGRect(origin: .zero, size: size))
        }
        let box = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
        var used = text.boundingRect(with: box.size, options: [.usesLineFragmentOrigin, .usesFontLeading]).height
        var bottom = box.minY
        if maxLines > 0, lineHeight > 0 {
            // At most `maxLines`: the room for half a line more means a further line never fits,
            // so the last one that does ends in an ellipsis instead.
            used = min(used, lineHeight * CGFloat(maxLines))
            let top = box.midY + min(used, box.height) / 2
            bottom = max(box.minY, top - lineHeight * (CGFloat(maxLines) + 0.5))
        }
        // Centred vertically. The box runs on below the text, so a line that measures a touch
        // taller than `used` says is never dropped.
        let top = box.midY + min(used, box.height) / 2
        let rect = CGRect(x: box.minX, y: bottom, width: box.width, height: top - bottom)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
        switch effect {
        case nil:
            text.draw(with: rect, options: options)
        case .shadow(let offset, let blur, let colour)?:
            ctx.setShadow(offset: offset, blur: blur, color: colour)
            text.draw(with: rect, options: options)
        case .glow(let blur, let colour)?:
            // The glow alone first: the text drawn well off the image with its shadow cast back
            // onto it. Then the text itself on top, once, so its edges stay crisp.
            let away = size.width + 4 * blur
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: -away, height: 0), blur: blur, color: colour)
            text.draw(with: rect.offsetBy(dx: away, dy: 0), options: options)
            ctx.restoreGState()
            text.draw(with: rect, options: options)
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// The printed song card: title and artist in dark ink on white (the card's own colour
    /// comes from the render underneath, through the multiply).
    static func card(title: String, artist: String, size: CGSize, style: SceneLayout.CardStyle = .plain) -> CGImage? {
        switch style {
        case .plain: break
        case .ticket: return ticket(title: title, artist: artist, size: size)
        case .plant: return plantLabel(title: title, artist: artist, size: size)
        }
        let ink = NSColor(srgbRed: 0.17, green: 0.12, blue: 0.09, alpha: 1)
        let faint = NSColor(srgbRed: 0.45, green: 0.36, blue: 0.29, alpha: 1)
        let u = size.height / 100
        let s = NSMutableAttributedString()
        if !title.isEmpty {
            s.append(NSAttributedString(string: "NOW PLAYING\n", attributes: [
                .font: NSFont.systemFont(ofSize: 7.5 * u, weight: .semibold), .kern: 1.6 * u,
                .foregroundColor: faint, .paragraphStyle: paragraph(.center)]))
            s.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 4 * u)]))
            // Long titles shrink to fit on two lines, long artists on one; words are never split.
            let width = size.width - 20 * u
            let titleSize = fittingSize(title, width: width, lines: 2, largest: 15 * u, smallest: 7 * u) {
                serif($0, weight: .semibold)
            }
            s.append(NSAttributedString(string: title, attributes: [
                .font: serif(titleSize, weight: .semibold),
                .foregroundColor: ink, .paragraphStyle: paragraph(.center, lines: 0)]))
            if !artist.isEmpty {
                let artistSize = fittingSize(artist, width: width, lines: 1, largest: 10.5 * u, smallest: 6.5 * u) {
                    serif($0, italic: true)
                }
                s.append(NSAttributedString(string: "\n" + artist, attributes: [
                    .font: serif(artistSize, italic: true), .foregroundColor: faint,
                    .paragraphStyle: paragraph(.center)]))
            }
        }
        return image(s, size: size, inset: 10 * u, background: CGColor(gray: 1, alpha: 1))
    }

    /// The song card as a train ticket: the song on the main part, and a stub on the right
    /// past a row of perforations. Each song gets its own ticket number.
    static func ticket(title: String, artist: String, size: CGSize) -> CGImage? {
        let ink = NSColor(srgbRed: 0.15, green: 0.12, blue: 0.13, alpha: 1)
        let red = NSColor(srgbRed: 0.62, green: 0.16, blue: 0.12, alpha: 1)
        let w = Int(size.width), h = Int(size.height)
        guard w > 0, h > 0, let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))

        let u = size.height / 100
        let tear = size.width * ticketStub
        let main = CGRect(x: 0, y: 0, width: tear, height: size.height)
        let stub = CGRect(x: tear, y: 0, width: size.width - tear, height: size.height)
        ctx.setStrokeColor(red.cgColor)
        ctx.setLineWidth(1.1 * u)
        ctx.addPath(CGPath(roundedRect: main.insetBy(dx: 7 * u, dy: 7 * u), cornerWidth: 5 * u, cornerHeight: 5 * u, transform: nil))
        ctx.strokePath()
        ctx.setStrokeColor(red.withAlphaComponent(0.7).cgColor)
        ctx.setLineCap(.round)
        ctx.setLineWidth(1.6 * u)
        ctx.setLineDash(phase: 0, lengths: [0.01, 4.6 * u])
        ctx.move(to: CGPoint(x: tear, y: 8 * u))
        ctx.addLine(to: CGPoint(x: tear, y: 92 * u))
        ctx.strokePath()

        // The stub, printed sideways. Blank tickets have no number.
        let side = NSMutableAttributedString(string: "NIGHT TRAIN", attributes: [
            .font: NSFont.systemFont(ofSize: 9 * u, weight: .bold), .kern: 1.4 * u,
            .foregroundColor: red, .paragraphStyle: paragraph(.center)])
        if !title.isEmpty {
            side.append(NSAttributedString(string: "\nNo. " + String(format: "%05d", ticketNumber(title: title, artist: artist)), attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 9 * u, weight: .medium),
                .foregroundColor: ink, .paragraphStyle: paragraph(.center)]))
        }
        if let picture = image(side, size: CGSize(width: stub.height, height: stub.width), inset: 3 * u, background: nil) {
            ctx.saveGState()
            ctx.translateBy(x: stub.midX, y: stub.midY)
            ctx.rotate(by: .pi / 2)
            ctx.draw(picture, in: CGRect(x: -stub.height / 2, y: -stub.width / 2, width: stub.height, height: stub.width))
            ctx.restoreGState()
        }

        if !title.isEmpty {
            let s = NSMutableAttributedString(string: "NOW PLAYING\n", attributes: [
                .font: NSFont.systemFont(ofSize: 8 * u, weight: .bold), .kern: 1.8 * u,
                .foregroundColor: red, .paragraphStyle: paragraph(.center)])
            s.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 3 * u)]))
            let width = main.width - 28 * u
            let titleSize = fittingSize(title, width: width, lines: 2, largest: 18 * u, smallest: 8 * u) {
                serif($0, weight: .bold)
            }
            s.append(NSAttributedString(string: title, attributes: [
                .font: serif(titleSize, weight: .bold), .foregroundColor: ink, .paragraphStyle: paragraph(.center)]))
            if !artist.isEmpty {
                let artistSize = fittingSize(artist, width: width, lines: 1, largest: 12 * u, smallest: 7 * u) {
                    serif($0, italic: true)
                }
                s.append(NSAttributedString(string: "\n" + artist, attributes: [
                    .font: serif(artistSize, italic: true), .foregroundColor: ink.withAlphaComponent(0.8),
                    .paragraphStyle: paragraph(.center)]))
            }
            if let picture = image(s, size: main.size, inset: 13 * u, background: nil) { ctx.draw(picture, in: main) }
        }
        return ctx.makeImage()
    }

    /// Where the stub starts, across the ticket: `TICKET_STUB` in `art/scene/build_scene.py`.
    private static let ticketStub: CGFloat = 0.76

    /// The song card as a gardener's plant label: the title as the plant's name and the artist in
    /// italics beneath, as its Latin name would be, with a little sprig between. The words go on
    /// the plate; the stake below it stays blank.
    static func plantLabel(title: String, artist: String, size: CGSize) -> CGImage? {
        let ink = NSColor(srgbRed: 0.13, green: 0.15, blue: 0.11, alpha: 1)
        let green = NSColor(srgbRed: 0.20, green: 0.36, blue: 0.17, alpha: 1)
        let w = Int(size.width), h = Int(size.height)
        guard w > 0, h > 0, let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))

        let foot = size.height * plantPlate
        let plate = CGRect(x: 0, y: foot, width: size.width, height: size.height - foot)
        let u = plate.height / 100
        ctx.setStrokeColor(green.cgColor)
        ctx.setLineWidth(1.2 * u)
        ctx.addPath(CGPath(roundedRect: plate.insetBy(dx: 6 * u, dy: 6 * u), cornerWidth: 8 * u, cornerHeight: 8 * u, transform: nil))
        ctx.strokePath()
        guard !title.isEmpty else { return ctx.makeImage() }

        // The sprig, near the top: a stem lying on its side with pairs of leaves.
        let y = plate.maxY - 19 * u
        ctx.setLineCap(.round)
        ctx.setLineWidth(1.0 * u)
        ctx.move(to: CGPoint(x: plate.midX - 17 * u, y: y))
        ctx.addLine(to: CGPoint(x: plate.midX + 13 * u, y: y))
        ctx.strokePath()
        ctx.setFillColor(green.cgColor)
        func leaf(at p: CGPoint, angle: CGFloat, length: CGFloat) {
            ctx.saveGState()
            ctx.translateBy(x: p.x, y: p.y)
            ctx.rotate(by: angle)
            ctx.move(to: .zero)
            ctx.addQuadCurve(to: CGPoint(x: length, y: 0), control: CGPoint(x: length * 0.45, y: length * 0.42))
            ctx.addQuadCurve(to: .zero, control: CGPoint(x: length * 0.45, y: -length * 0.42))
            ctx.fillPath()
            ctx.restoreGState()
        }
        for k in 0..<4 {
            let x = plate.midX + (CGFloat(k) * 7 - 12) * u
            for side in [CGFloat(1), -1] { leaf(at: CGPoint(x: x, y: y), angle: side * 0.85, length: (10 - CGFloat(k)) * u) }
        }
        leaf(at: CGPoint(x: plate.midX + 12 * u, y: y), angle: 0, length: 8 * u)

        let words = CGRect(x: plate.minX, y: plate.minY + 8 * u, width: plate.width, height: 64 * u)
        let width = plate.width - 28 * u
        let s = NSMutableAttributedString()
        let titleSize = fittingSize(title, width: width, lines: 2, largest: 20 * u, smallest: 9 * u) {
            serif($0, weight: .bold)
        }
        s.append(NSAttributedString(string: title, attributes: [
            .font: serif(titleSize, weight: .bold), .foregroundColor: ink, .paragraphStyle: paragraph(.center)]))
        if !artist.isEmpty {
            let artistSize = fittingSize(artist, width: width, lines: 1, largest: 13 * u, smallest: 8 * u) {
                serif($0, italic: true)
            }
            s.append(NSAttributedString(string: "\n" + artist, attributes: [
                .font: serif(artistSize, italic: true), .foregroundColor: green, .paragraphStyle: paragraph(.center)]))
        }
        if let picture = image(s, size: words.size, inset: 12 * u, background: nil) { ctx.draw(picture, in: words) }
        return ctx.makeImage()
    }

    /// Where the plate starts, up the plant label: `PLANT_PLATE` in `art/scene/build_scene.py`.
    private static let plantPlate: CGFloat = 0.30

    /// The same number for the same song every time (Swift's own hashes change every launch).
    private static func ticketNumber(title: String, artist: String) -> Int {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325   // FNV-1a
        for byte in (title + "\u{1}" + artist).utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return Int(hash % 100_000)
    }

    /// A shadow or glow drawn with text.
    enum LyricEffect {
        case shadow(offset: CGSize, blur: CGFloat, colour: CGColor)
        case glow(blur: CGFloat, colour: CGColor)
    }

    /// The room's own lyric colour, a cream, before the wall's light dims it.
    static let roomInk = WallLyricStyle.RGB(red: 1.0, green: 0.93, blue: 0.80)

    /// A lyric line as if painted on the wall, in `style`, lit by `light` (the wall's
    /// brightness factor, 0 to 1). Drawn fully opaque: the style's opacity goes on the layer,
    /// so the text and its shadow fade together. Never more than two lines.
    static func wallLyric(_ text: String, size: CGSize, style: WallLyricStyle, light: CGFloat) -> CGImage? {
        let inset = size.height * 0.08
        let font = LyricFont(style)
        let ink = style.colour ?? roomInk
        let colour = NSColor(srgbRed: ink.red * light, green: ink.green * light, blue: ink.blue * light, alpha: 1)
        let para = paragraph(alignment(style.alignment, for: text))
        func attributes(_ size: CGFloat) -> [NSAttributedString.Key: Any] {
            var a: [NSAttributedString.Key: Any] = [.font: font.font(size), .foregroundColor: colour, .paragraphStyle: para]
            if font.needsSlant { a[.obliqueness] = 0.2 }
            return a
        }
        let scale = CGFloat(style.size)
        // Shrinks to fit two lines, down to 13%. Wider fonts may go a little further, to 10.5%;
        // a line that still doesn't fit ends in "…".
        let width = size.width - 2 * inset, words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var fontSize = fittingSize(text, width: width, lines: 2, largest: size.height * 0.21 * scale,
                                   smallest: size.height * 0.13 * scale, attributes: attributes)
        if !fits(text, words: words, width: width, lines: 2, attributes: attributes(fontSize)) {
            fontSize = fittingSize(text, width: width, lines: 2, largest: fontSize,
                                   smallest: size.height * 0.105 * scale, attributes: attributes)
        }
        let a = attributes(fontSize)
        // Shadows are sized from the text so they look the same in every scene, and kept
        // within the margin, since the image edge would cut them off.
        let k = CGFloat(style.shadowStrength), room = inset * 0.8
        let effect: LyricEffect?
        switch style.shadow {
        case .none:
            effect = nil
        case .soft:
            let drop = fontSize * (0.025 + 0.035 * k)
            effect = .shadow(offset: CGSize(width: drop * 0.6, height: -drop),
                             blur: min(fontSize * (0.06 + 0.16 * k), room - drop),
                             colour: CGColor(gray: 0, alpha: 0.30 + 0.45 * k))
        case .glow:
            effect = .glow(blur: min(fontSize * (0.12 + 0.28 * k), room),
                           colour: colour.withAlphaComponent(0.45 + 0.55 * k).cgColor)
        }
        return image(NSAttributedString(string: text, attributes: a), size: size, inset: inset, background: nil,
                     maxLines: 2, lineHeight: lineHeight(a[.font] as! NSFont), effect: effect)
    }

    /// Leading and trailing follow the line's own direction, so right-to-left lyrics work.
    private static func alignment(_ a: WallLyricStyle.Alignment, for text: String) -> NSTextAlignment {
        switch a {
        case .center: return .center
        case .leading: return isRightToLeft(text) ? .right : .left
        case .trailing: return isRightToLeft(text) ? .left : .right
        }
    }

    /// Whether the first letter is Hebrew, Arabic or another right-to-left script.
    private static func isRightToLeft(_ text: String) -> Bool {
        for s in text.unicodeScalars where s.properties.isAlphabetic {
            let v = s.value
            return (0x0590...0x08FF).contains(v) || (0xFB1D...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v)
                || (0x10800...0x10FFF).contains(v) || (0x1E800...0x1EFFF).contains(v)
        }
        return false
    }

    /// A subtitle: white text on a dark rounded band, sized to fit the text.
    static func subtitle(_ text: String, maxWidth: CGFloat, pointSize: CGFloat, scale: CGFloat) -> CGImage? {
        let s = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: pointSize * scale, weight: .medium),
            .foregroundColor: NSColor.white, .paragraphStyle: paragraph(.center)])
        let pad = pointSize * 0.7 * scale
        let used = s.boundingRect(with: CGSize(width: maxWidth * scale - 2 * pad, height: .greatestFiniteMagnitude),
                                  options: [.usesLineFragmentOrigin, .usesFontLeading])
        let size = CGSize(width: ceil(used.width + 2 * pad), height: ceil(used.height + 1.2 * pad))
        let w = Int(size.width), h = Int(size.height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let band = CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: pad, cornerHeight: pad, transform: nil)
        ctx.addPath(band)
        ctx.setFillColor(CGColor(red: 0.05, green: 0.04, blue: 0.03, alpha: 0.62))
        ctx.fillPath()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        s.draw(with: CGRect(x: pad, y: 0.6 * pad, width: size.width - 2 * pad, height: used.height),
               options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}

/// The font a wall lyric style asks for, worked out once and then made at any size.
@MainActor
struct LyricFont {
    private let descriptor: NSFontDescriptor?
    private let family: String?
    private let weight: NSFont.Weight
    private let managerWeight: Int
    private let italicTrait: Bool
    /// The face has no italic, so the text is slanted instead.
    let needsSlant: Bool

    init(_ style: WallLyricStyle) {
        weight = switch style.weight {
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .bold: .bold
        }
        // NSFontManager weighs fonts from 0 to 15: 5 is regular, 9 bold.
        managerWeight = switch style.weight {
        case .light: 3
        case .regular: 5
        case .medium: 6
        case .bold: 9
        }
        var family: String?
        var design: NSFontDescriptor.SystemDesign = .serif
        switch style.font {
        case .classic: design = .serif
        case .modern: design = .default
        case .rounded: design = .rounded
        case .typewriter: design = .monospaced
        case .family(let name):
            if NSFontManager.shared.availableFontFamilies.contains(name) { family = name }
        }
        self.family = family
        if let family {
            descriptor = nil
            let m = NSFontManager.shared
            let italic = style.italic ? m.font(withFamily: family, traits: .italicFontMask, weight: managerWeight, size: 20) : nil
            italicTrait = italic.map { m.traits(of: $0).contains(.italicFontMask) } ?? false
        } else {
            var d = NSFont.systemFont(ofSize: 20, weight: weight).fontDescriptor
            d = d.withDesign(design) ?? d
            var italic = false
            if style.italic {
                let i = d.withSymbolicTraits(.italic)
                if let f = NSFont(descriptor: i, size: 20), f.fontDescriptor.symbolicTraits.contains(.italic) {
                    d = i
                    italic = true
                }
            }
            descriptor = d
            italicTrait = italic
        }
        needsSlant = style.italic && !italicTrait
    }

    func font(_ size: CGFloat) -> NSFont {
        if let family {
            let m = NSFontManager.shared
            return (italicTrait ? m.font(withFamily: family, traits: .italicFontMask, weight: managerWeight, size: size) : nil)
                ?? m.font(withFamily: family, traits: [], weight: managerWeight, size: size)
                ?? .systemFont(ofSize: size, weight: weight)
        }
        return descriptor.flatMap { NSFont(descriptor: $0, size: size) } ?? .systemFont(ofSize: size, weight: weight)
    }
}
