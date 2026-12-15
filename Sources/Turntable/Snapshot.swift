import AppKit
import Metal
import QuartzCore
import TurntableCore

/// Renders the desktop scene to a PNG with Core Animation's own offscreen renderer, so
/// perspective transforms and blend modes come out exactly as on screen. Layers are drawn
/// at their resting (model) positions: a playing record shows the arm on the record.
@MainActor
enum Snapshot {
    static func write(model: DisplayModel, assets: SceneAssets?, options: SceneOptions, lyric: String?, to path: String) {
        let view: any DesktopScene
        let size: CGSize
        if let assets {
            size = assets.layout.size   // one point per plate pixel
            view = PlateSceneView(frame: CGRect(origin: .zero, size: size), assets: assets)
        } else {
            let t = TurntableSceneView(height: 640, scale: 1)
            size = t.frame.size
            view = t
        }
        if assets?.layout.plateRect != nil {   // wallpaper mode: a plain stand-in wallpaper, so the shadow shows
            view.layer?.backgroundColor = CGColor(red: 0.42, green: 0.50, blue: 0.58, alpha: 1)
        }
        view.options = options
        view.show(model, animated: false)
        view.showLyric(lyric)
        CATransaction.flush()
        guard let layer = view.layer, let png = render(layer, size: size) else {
            log.error("snapshot: rendering failed")
            return
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            log.notice("snapshot written to \(path, privacy: .public)")
        } catch {
            log.error("snapshot: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func render(_ layer: CALayer, size: CGSize) -> Data? {
        let w = Int(size.width), h = Int(size.height)
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .managed
        guard let texture = device.makeTexture(descriptor: desc),
              let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: sRGB])
        renderer.layer = layer
        renderer.bounds = CGRect(origin: .zero, size: size)
        // The renderer only sees layers committed after it was attached: commit once more.
        CATransaction.begin()
        layer.backgroundColor = layer.backgroundColor ?? CGColor(gray: 0, alpha: 1)
        layer.setNeedsDisplay()
        CATransaction.commit()
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()

        guard let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return nil }
        blit.synchronize(resource: texture)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()

        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        // Core Animation drew with y up, so the texture's first row is the bottom of the picture.
        var flipped = [UInt8](repeating: 0, count: bytes.count)
        let row = w * 4
        for y in 0..<h {
            flipped.replaceSubrange((h - 1 - y) * row..<(h - y) * row, with: bytes[y * row..<(y + 1) * row])
        }
        bytes = flipped
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                  space: sRGB, bitmapInfo: info, provider: provider, decode: nil,
                                  shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}
