import AppKit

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

    /// Text laid out in `size` (pixels), on `background` (or transparent), centred vertically.
    static func image(_ text: NSAttributedString, size: CGSize, inset: CGFloat, background: CGColor?,
                      maxLines: Int = 0) -> CGImage? {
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
        let used = text.boundingRect(with: box.size, options: [.usesLineFragmentOrigin, .usesFontLeading])
        // Centred vertically. The box runs down to the bottom edge, so a line that measures a
        // touch taller than `used` says is never dropped.
        let top = box.midY + min(used.height, box.height) / 2
        let rect = CGRect(x: box.minX, y: box.minY, width: box.width, height: top - box.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        text.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// The printed song card: title and artist in dark ink on white (the card's own colour
    /// comes from the render underneath, through the multiply).
    static func card(title: String, artist: String, size: CGSize) -> CGImage? {
        let ink = NSColor(srgbRed: 0.17, green: 0.12, blue: 0.09, alpha: 1)
        let faint = NSColor(srgbRed: 0.45, green: 0.36, blue: 0.29, alpha: 1)
        let u = size.height / 100
        let s = NSMutableAttributedString()
        if !title.isEmpty {
            s.append(NSAttributedString(string: "NOW PLAYING\n", attributes: [
                .font: NSFont.systemFont(ofSize: 7.5 * u, weight: .semibold), .kern: 1.6 * u,
                .foregroundColor: faint, .paragraphStyle: paragraph(.center)]))
            s.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 4 * u)]))
            s.append(NSAttributedString(string: title, attributes: [
                .font: serif(title.count > 26 ? 12 * u : 15 * u, weight: .semibold),
                .foregroundColor: ink, .paragraphStyle: paragraph(.center)]))
            if !artist.isEmpty {
                s.append(NSAttributedString(string: "\n" + artist, attributes: [
                    .font: serif(10.5 * u, italic: true), .foregroundColor: faint,
                    .paragraphStyle: paragraph(.center)]))
            }
        }
        return image(s, size: size, inset: 10 * u, background: CGColor(gray: 1, alpha: 1))
    }

    /// A lyric line as if painted on the wall, in `colour`.
    static func wallLyric(_ text: String, size: CGSize, colour: NSColor) -> CGImage? {
        let s = NSAttributedString(string: text, attributes: [
            .font: serif(size.height * 0.21, weight: .medium, italic: true),
            .foregroundColor: colour, .paragraphStyle: paragraph(.center)])
        return image(s, size: size, inset: size.height * 0.08, background: nil)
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
