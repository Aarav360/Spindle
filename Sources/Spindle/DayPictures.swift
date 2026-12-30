import AppKit
import CoreImage
import IOSurface
import SpindleCore

/// Small pictures of a scene with a moving day, one for every half hour, side by side in one file.
/// Settings shows its sky choices with them.
@MainActor
enum DayPictures {
    static let count = 48
    private static let side = 144   // pixels
    /// The part of the scene in them: plants on the ledge and hanging, with the sky behind, and the
    /// spot where the sun and the moon stand highest. In fractions of the picture's width and height.
    private static let crop = CGRect(x: 0.215, y: 0.0, width: 0.345, height: 0.345 * 3024 / 1964)

    /// The pictures of scene `name`, from midnight on; empty if it has none.
    static func load(named name: String) -> [CGImage] {
        for base in SceneAssets.folders(named: name) {
            guard let layout = try? SceneLayout.load(from: base.appending(path: "scene.json")) else { continue }
            guard let file = layout.day?.hours, let strip = SceneAssets.image(base.appending(path: file)) else { return [] }
            let side = strip.height
            guard strip.width == side * count else { return [] }
            return (0..<count).compactMap { strip.cropping(to: CGRect(x: $0 * side, y: 0, width: side, height: side)) }
        }
        return []
    }

    /// Draws them (scripts/export-scenes.sh does, through `--day-pictures`). Returns whether it could.
    static func write(_ assets: SceneAssets, to path: String) -> Bool {
        let size = assets.layout.size, context = CIContext()
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB), let room = assets.dayRoom(),
              let strip = CGContext(data: nil, width: side * count, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
        strip.interpolationQuality = .high
        let part = CGRect(x: crop.minX * size.width, y: crop.minY * size.height,
                          width: crop.width * size.width, height: crop.height * size.height).integral
        for i in 0..<count {
            let layer = CALayer()
            guard let day = DayCycle(load: { room }, layer: layer, time: .fixed(Double(i) * 24 / Double(count)), second: nil) else { return false }
            day.setSize(width: Int(size.width), height: Int(size.height))
            guard let surface = layer.contents as? IOSurface else { return false }
            let image = CIImage(ioSurface: surface)
            guard let whole = context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: sRGB),
                  let square = whole.cropping(to: part) else { return false }
            strip.draw(square, in: CGRect(x: i * side, y: 0, width: side, height: side))
        }
        guard let picture = strip.makeImage(),
              let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
