// Draws Turntable's app icon: a record with an amber label and a tonearm, on a walnut
// tile, following the macOS icon grid (an 824 pt tile on a 1024 pt canvas).
// Usage: swift art/icon/make_icon.swift OUT.png
import AppKit
import CoreGraphics

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.displayP3)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r, g, b, a])! }
func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
}
// Seeded randomness, so the grain is the same every run.
var seed: UInt64 = 0x7475726e
func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }

// A sweep gradient around a centre, drawn as thin wedges (Core Graphics has none built in).
func conic(_ stops: [(CGFloat, [CGFloat])], center: CGPoint, radius: CGFloat, angle: CGFloat) {
    let n = 720
    for k in 0..<n {
        let t = CGFloat(k) / CGFloat(n)
        let j = stops.lastIndex { $0.0 <= t } ?? 0
        let a = stops[j], b = stops[min(j + 1, stops.count - 1)]
        let f = b.0 > a.0 ? (t - a.0) / (b.0 - a.0) : 0
        let col = (0..<4).map { a.1[$0] + (b.1[$0] - a.1[$0]) * f }
        let a0 = angle + t * 2 * .pi, a1 = angle + (t + 1.5 / CGFloat(n)) * 2 * .pi
        ctx.move(to: center)
        ctx.addArc(center: center, radius: radius, startAngle: a0, endAngle: a1, clockwise: false)
        ctx.closePath()
        ctx.setFillColor(rgb(col[0], col[1], col[2], col[3]))
        ctx.fillPath()
    }
}

// Tile, with the soft drop shadow macOS icons have.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: rgb(0, 0, 0, 0.35))
ctx.addPath(tilePath); ctx.setFillColor(rgb(0.25, 0.15, 0.08)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
// Walnut: warm at the top, darker at the bottom.
ctx.drawLinearGradient(gradient([(0, rgb(0.47, 0.29, 0.16)), (0.55, rgb(0.33, 0.20, 0.11)), (1, rgb(0.19, 0.11, 0.06))]),
                       start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
// Grain: long, faint, slightly wavy lines.
for _ in 0..<70 {
    let y0 = tile.minY + rnd() * tile.height
    let path = CGMutablePath()
    path.move(to: CGPoint(x: tile.minX - 20, y: y0))
    var x = tile.minX - 20
    while x < tile.maxX + 20 {
        x += 60
        path.addLine(to: CGPoint(x: x, y: y0 + sin(x / 90 + y0) * 4 + (rnd() - 0.5) * 3))
    }
    ctx.addPath(path)
    let dark = rnd() < 0.6
    ctx.setStrokeColor(dark ? rgb(0.12, 0.06, 0.02, 0.10 + rnd() * 0.12) : rgb(0.75, 0.52, 0.32, 0.05 + rnd() * 0.06))
    ctx.setLineWidth(1 + rnd() * 2.5)
    ctx.strokePath()
}
// A lamp-like glow from the top left, and a thin highlight on the top edge.
ctx.drawRadialGradient(gradient([(0, rgb(1, 0.85, 0.6, 0.22)), (1, rgb(1, 0.85, 0.6, 0))]),
                       startCenter: CGPoint(x: 260, y: 860), startRadius: 0,
                       endCenter: CGPoint(x: 260, y: 860), endRadius: 620, options: [])
ctx.restoreGState()
ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 184, cornerHeight: 184, transform: nil))
ctx.setStrokeColor(rgb(1, 0.85, 0.65, 0.18)); ctx.setLineWidth(3); ctx.strokePath()

// Platter and record.
let c = CGPoint(x: 470, y: 470)
let R: CGFloat = 318
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: rgb(0, 0, 0, 0.55))
ctx.addEllipse(in: CGRect(x: c.x - R - 14, y: c.y - R - 14, width: 2 * (R + 14), height: 2 * (R + 14)))
ctx.setFillColor(rgb(0.62, 0.62, 0.64)); ctx.fillPath()
ctx.restoreGState()
// Brushed rim.
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: c.x - R - 14, y: c.y - R - 14, width: 2 * (R + 14), height: 2 * (R + 14))); ctx.clip()
conic([(0, [0.85, 0.85, 0.87, 1]), (0.25, [0.48, 0.48, 0.5, 1]), (0.5, [0.9, 0.9, 0.92, 1]),
       (0.75, [0.45, 0.45, 0.47, 1]), (1, [0.85, 0.85, 0.87, 1])], center: c, radius: R + 16, angle: 0.6)
ctx.restoreGState()

ctx.addEllipse(in: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R))
ctx.setFillColor(rgb(0.055, 0.055, 0.06)); ctx.fillPath()
// Grooves, with a few wider gaps between tracks.
var r = R - 10
var i = 0
while r > 128 {
    let gap = [4, 11, 19].contains(i % 23)
    ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    ctx.setStrokeColor(gap ? rgb(0, 0, 0, 0.9) : rgb(1, 1, 1, 0.045 + rnd() * 0.03))
    ctx.setLineWidth(gap ? 3 : 1.2)
    ctx.strokePath()
    r -= gap ? 5 : 4.2
    i += 1
}
// Light catching the grooves in two opposite wedges.
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)); ctx.clip()
conic([(0, [1, 1, 1, 0]), (0.08, [1, 0.92, 0.8, 0.30]), (0.16, [1, 1, 1, 0]),
       (0.5, [1, 1, 1, 0]), (0.58, [0.85, 0.9, 1, 0.20]), (0.66, [1, 1, 1, 0]), (1, [1, 1, 1, 0])],
      center: c, radius: R, angle: 0.35)
ctx.restoreGState()

// Amber label.
let L: CGFloat = 118
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: c.x - L, y: c.y - L, width: 2 * L, height: 2 * L)); ctx.clip()
ctx.drawRadialGradient(gradient([(0, rgb(0.98, 0.62, 0.30)), (1, rgb(0.85, 0.42, 0.15))]),
                       startCenter: CGPoint(x: c.x - 30, y: c.y + 40), startRadius: 0, endCenter: c, endRadius: L, options: [.drawsAfterEndLocation])
ctx.restoreGState()
for (rr, a) in [(L - 14, 0.35), (L - 60, 0.25)] as [(CGFloat, CGFloat)] {
    ctx.addEllipse(in: CGRect(x: c.x - rr, y: c.y - rr, width: 2 * rr, height: 2 * rr))
    ctx.setStrokeColor(rgb(0.45, 0.18, 0.04, a)); ctx.setLineWidth(3); ctx.strokePath()
}
// Spindle.
ctx.addEllipse(in: CGRect(x: c.x - 11, y: c.y - 11, width: 22, height: 22))
ctx.setFillColor(rgb(0.88, 0.88, 0.9)); ctx.fillPath()

// Tonearm: a pivot at the top right, the arm angled onto the record.
let pivot = CGPoint(x: 815, y: 790)
let head = CGPoint(x: 640, y: 365)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: -6, height: -12), blur: 14, color: rgb(0, 0, 0, 0.5))
ctx.setLineCap(.round)
ctx.move(to: pivot)
ctx.addLine(to: CGPoint(x: 790, y: 560))
ctx.addLine(to: head)
ctx.setStrokeColor(rgb(0.86, 0.86, 0.88)); ctx.setLineWidth(20); ctx.strokePath()
// Headshell.
ctx.translateBy(x: head.x, y: head.y)
ctx.rotate(by: atan2(head.y - 560, head.x - 790))
ctx.addPath(CGPath(roundedRect: CGRect(x: -10, y: -24, width: 74, height: 48), cornerWidth: 10, cornerHeight: 10, transform: nil))
ctx.setFillColor(rgb(0.18, 0.18, 0.2)); ctx.fillPath()
ctx.restoreGState()
// Highlight along the arm.
ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: pivot.x - 4, y: pivot.y))
ctx.addLine(to: CGPoint(x: 786, y: 560))
ctx.addLine(to: CGPoint(x: head.x + 6, y: head.y + 8))
ctx.setStrokeColor(rgb(1, 1, 1, 0.55)); ctx.setLineWidth(4); ctx.strokePath()
// Pivot base and counterweight.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: -4, height: -10), blur: 14, color: rgb(0, 0, 0, 0.5))
ctx.addEllipse(in: CGRect(x: pivot.x - 46, y: pivot.y - 46, width: 92, height: 92))
ctx.setFillColor(rgb(0.70, 0.70, 0.72)); ctx.fillPath()
ctx.restoreGState()
ctx.drawRadialGradient(gradient([(0, rgb(0.97, 0.97, 0.98)), (1, rgb(0.55, 0.55, 0.58))]),
                       startCenter: CGPoint(x: pivot.x - 12, y: pivot.y + 14), startRadius: 0,
                       endCenter: pivot, endRadius: 46, options: [])
ctx.addEllipse(in: CGRect(x: pivot.x - 17, y: pivot.y - 17, width: 34, height: 34))
ctx.setFillColor(rgb(0.28, 0.28, 0.3)); ctx.fillPath()

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
