import AppKit
import ImageIO
import TurntableCore

/// A rendered scene from `App/Scenes/<name>/`: the background plate, tonearm frames,
/// sleeve masks, placeholder covers and the layout that says where they all go.
@MainActor
final class SceneAssets {
    let base: URL
    let layout: SceneLayout
    let plan: ArmPlan
    let plate: CGImage
    /// In the same order as `layout.sleeves`.
    let masks: [CGImage?]
    let placeholders: [String: CGImage]

    private var armCache: [Int: CGImage] = [:]

    private init(base: URL, layout: SceneLayout, plate: CGImage) {
        self.base = base
        self.layout = layout
        self.plate = plate
        plan = ArmPlan(layout.arm)
        masks = layout.sleeves.map { Self.image(base.appending(path: $0.mask)) }
        placeholders = layout.placeholderCovers.compactMapValues { Self.image(base.appending(path: $0)) }
    }

    /// Looks in the app bundle, then (for `swift run` during development) next to the sources.
    static func load(named name: String = "listening-room") -> SceneAssets? {
        var candidates: [URL] = []
        // For development: TURNTABLE_SCENE_DIR points straight at an exported scene folder.
        if let dir = ProcessInfo.processInfo.environment["TURNTABLE_SCENE_DIR"] { candidates.append(URL(fileURLWithPath: dir)) }
        if let res = Bundle.main.resourceURL { candidates.append(res.appending(path: "Scenes/\(name)")) }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        candidates.append(repo.appending(path: "App/Scenes/\(name)"))
        for base in candidates {
            let json = base.appending(path: "scene.json")
            guard FileManager.default.fileExists(atPath: json.path) else { continue }
            do {
                let layout = try SceneLayout.load(from: json)
                // The plate is decoded by Core Animation when it is first drawn, not here,
                // so only one full-size copy of it exists.
                guard let plate = image(base.appending(path: layout.plate), decodeNow: false) else {
                    log.error("scene \(name, privacy: .public): can't read \(layout.plate, privacy: .public)")
                    return nil
                }
                return SceneAssets(base: base, layout: layout, plate: plate)
            } catch {
                log.error("scene \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                return nil
            }
        }
        log.error("scene \(name, privacy: .public) not found")
        return nil
    }

    /// The tonearm frame at `index`. Keeps the last few, which covers a swing in either direction.
    func armFrame(_ index: Int) -> CGImage? {
        guard layout.arm.frames.indices.contains(index) else { return nil }
        if let hit = armCache[index] { return hit }
        guard let img = Self.image(base.appending(path: layout.arm.frames[index].file)) else { return nil }
        if armCache.count >= 4, let far = armCache.keys.max(by: { abs($0 - index) < abs($1 - index) }) {
            armCache[far] = nil
        }
        armCache[index] = img
        return img
    }

    static func image(_ url: URL, decodeNow: Bool = true) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: decodeNow] as CFDictionary)
    }
}
