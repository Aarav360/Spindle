import AppKit
import ImageIO

/// The user's wallpaper for a screen, read from the file macOS says it uses, decoded at the
/// screen's size. Only used in wallpaper mode with the desktop icons hidden.
@MainActor
enum Wallpaper {
    struct Image {
        let image: CGImage
        /// Fill the screen (cropping) rather than fit inside it.
        let fills: Bool
        let fill: CGColor?
    }

    /// `nil` if the wallpaper isn't a picture this can read (some moving wallpapers).
    static func image(for screen: NSScreen) -> Image? {
        let ws = NSWorkspace.shared
        guard let url = ws.desktopImageURL(for: screen),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let pixels = Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor)
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary) else {
            log.notice("wallpaper: can't read it, so icons stay visible in wallpaper mode")
            return nil
        }
        let options = ws.desktopImageOptions(for: screen) ?? [:]
        let clipping = options[.allowClipping] as? Bool ?? true
        let fill = (options[.fillColor] as? NSColor)?.cgColor
        return Image(image: cg, fills: clipping, fill: fill)
    }
}
