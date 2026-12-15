import AppKit
import SwiftUI
import TurntableCore

/// Settings › Lyrics: ready-made looks for the wall lyric, one click each. Each tile is drawn
/// the way the desktop draws the lyric, on a piece of the current scene's wall.
struct LyricPresetPicker: View {
    @Bindable var model: SettingsModel
    @State private var swatches = PresetSwatches()

    var body: some View {
        let chosen = WallLyricPreset.matching(model.wallStyle)?.id
        Card(title: "Style presets",
             footer: chosen == nil
                ? "You've made your own style. Pick a preset to start again from it."
                : "Pick a look, then fine-tune it under On the wall.") {
            HStack(alignment: .top, spacing: 10) {
                ForEach(WallLyricPreset.all) { preset in
                    tile(preset, selected: preset.id == chosen)
                }
            }
        }
    }

    private func tile(_ preset: WallLyricPreset, selected: Bool) -> some View {
        Button {
            model.wallStyle = preset.style
            model.flushStyle()
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if let wall = swatches.wall(model.preview) {
                        Image(decorative: wall, scale: 2).resizable().scaledToFill()
                    } else {
                        Color(white: 0.35)
                    }
                    if let words = swatches.words(preset, preview: model.preview) {
                        Image(decorative: words, scale: 2).resizable().scaledToFit()
                            .opacity(preset.style.opacity)
                    }
                }
                .aspectRatio(PresetSwatches.aspect, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.25),
                                  lineWidth: selected ? 2.5 : 1))
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.accentColor)
                            .padding(5)
                    }
                }
                VStack(spacing: 1) {
                    Text(preset.name).font(.callout.weight(selected ? .semibold : .regular))
                    Text(preset.detail).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(preset.name) style: \(preset.detail)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The tiles' pictures, made once per scene while the Lyrics page is open: a piece of the
/// wall, and each preset's sample words drawn by `TextArt.wallLyric`, as on the desktop.
@MainActor
final class PresetSwatches {
    static let aspect: CGFloat = 1.6
    /// Pixels of each tile's picture (shown at half size, so sharp on Retina screens).
    private static let size = CGSize(width: 320, height: 200)
    private static let sample = "Sing along"

    private var source: CGImage?
    private var wallPiece: CGImage?
    private var drawn: [String: CGImage] = [:]

    func wall(_ preview: WallPreview?) -> CGImage? {
        refresh(preview)
        return wallPiece
    }

    func words(_ preset: WallLyricPreset, preview: WallPreview?) -> CGImage? {
        refresh(preview)
        if let image = drawn[preset.id] { return image }
        let image = TextArt.wallLyric(Self.sample, size: Self.size, style: preset.style, light: preview?.light ?? 0.8)
        drawn[preset.id] = image
        return image
    }

    /// Starts again when the scene changes.
    private func refresh(_ preview: WallPreview?) {
        guard preview?.image !== source else { return }
        source = preview?.image
        drawn = [:]
        wallPiece = preview.flatMap(Self.piece)
    }

    /// The middle of the wall, at the tiles' shape: the full height of the wall's bounding
    /// box, and as much of its width as that shape allows.
    private static func piece(of preview: WallPreview) -> CGImage? {
        let w = CGFloat(preview.image.width), h = CGFloat(preview.image.height)
        let xs = preview.corners.map { $0.x * w }, ys = preview.corners.map { $0.y * h }
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return nil }
        let box = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        var crop = box
        if box.width / box.height > aspect {
            crop.size.width = box.height * aspect
            crop.origin.x = box.midX - crop.width / 2
        } else {
            crop.size.height = box.width / aspect
            crop.origin.y = box.midY - crop.height / 2
        }
        return preview.image.cropping(to: crop.integral)   // image pixels, origin top left
    }
}
