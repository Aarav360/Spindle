import CoreGraphics
import Foundation
import Testing
@testable import SpindleCore

@Suite struct HomographyTests {
    @Test func mapsTheFourCornersExactly() throws {
        let square = [CGPoint(x: 0, y: 512), CGPoint(x: 512, y: 512), CGPoint(x: 512, y: 0), CGPoint(x: 0, y: 0)]
        // A label seen from above and in front: the far edge is narrower and squashed.
        let seen = [CGPoint(x: 1271, y: 667), CGPoint(x: 1460, y: 667), CGPoint(x: 1457, y: 589), CGPoint(x: 1255, y: 589)]
        let h = try #require(Homography(from: square, to: seen))
        for (p, q) in zip(square, seen) {
            let r = h.apply(p)
            #expect(abs(r.x - q.x) < 1e-6 && abs(r.y - q.y) < 1e-6)
        }
    }

    @Test func aScaleAndShiftIsLinear() throws {
        let from = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        let to = from.map { CGPoint(x: $0.x * 10 + 5, y: $0.y * 20 - 3) }
        let h = try #require(Homography(from: from, to: to))
        let mid = h.apply(CGPoint(x: 0.5, y: 0.25))
        #expect(abs(mid.x - 10) < 1e-9 && abs(mid.y - 2) < 1e-9)
        #expect(abs(h.m[6]) < 1e-12 && abs(h.m[7]) < 1e-12)
    }

    @Test func refusesPointsOnALine() {
        let line = (0..<4).map { CGPoint(x: $0, y: $0) }
        #expect(Homography(from: line, to: line) == nil)
    }
}

@Suite struct ArmPlanTests {
    let plan = ArmPlan(angles: (0...46).map { -92.0 - Double($0) }, restAngle: -92, startAngle: -116.3, endAngle: -137.3)

    @Test func restIsTheFirstFrame() {
        #expect(plan.restIndex == 0)
    }

    @Test func progressRunsFromLeadInToRunOut() {
        #expect(plan.angle(progress: 0) == -116.3)
        #expect(abs(plan.angle(progress: 1) - -137.3) < 1e-9)
        #expect(plan.frameIndex(progress: 0) == 24)
        #expect(plan.frameIndex(progress: 1) == 45)
        #expect(plan.frameIndex(progress: 0.5) == 35)
    }

    @Test func progressIsClamped() {
        #expect(plan.angle(progress: -3) == plan.angle(progress: 0))
        #expect(plan.angle(progress: 7) == plan.angle(progress: 1))
        #expect(plan.angle(progress: .nan) == plan.angle(progress: 0))
    }

    @Test func finerFramesPickTheNearest() {
        // One frame every 0.2°, as the scenes are exported now.
        let fine = ArmPlan(angles: (0..<228).map { -92 - 0.2 * Double($0) }, restAngle: -92,
                           startAngle: -116.326, endAngle: -137.269)
        #expect(fine.restIndex == 0)
        #expect(fine.frameIndex(for: -92.09) == 0)
        #expect(fine.frameIndex(for: -92.11) == 1)
        #expect(fine.frameIndex(progress: 0) == 122)    // -116.4°
        #expect(fine.frameIndex(progress: 1) == 226)    // -137.2°
        #expect(fine.frameIndex(for: -300) == 227)      // held at the ends
    }
}

@Suite struct SceneLayoutTests {
    let json = """
    {"version":1,"image":[1000,500],"plate":"plate.heic",
     "record":{"center":[0.5,0.5],"outline":[[0.4,0.5],[0.5,0.45],[0.6,0.5],[0.5,0.55]]},
     "label":[[0.45,0.48],[0.55,0.48],[0.55,0.52],[0.45,0.52]],
     "secondsPerRevolution":1.8,
     "sleeves":[{"name":"now-playing","corners":[[0.1,0.2],[0.3,0.2],[0.3,0.6],[0.1,0.6]],"mask":"masks/now-playing.png","maskRect":[90,90,220,220]}],
     "arm":{"rect":[600,200,100,50],"frames":[{"file":"arm/000.png","angle":-92}],"restAngle":-92,"startAngle":-116,"endAngle":-137},
     "placeholderCovers":{"now-playing":"covers/now-playing.png"}}
    """

    @Test func decodesAndFlipsToBottomLeftPixels() throws {
        let layout = try JSONDecoder().decode(SceneLayout.self, from: Data(json.utf8))
        #expect(layout.size == CGSize(width: 1000, height: 500))
        #expect(layout.pixel([0.1, 0.2]) == CGPoint(x: 100, y: 400))
        #expect(layout.pixelRect([600, 200, 100, 50]) == CGRect(x: 600, y: 250, width: 100, height: 50))
        let r = layout.recordRect
        #expect(abs(r.minX - 400) < 1e-9 && abs(r.minY - 225) < 1e-9 && abs(r.width - 200) < 1e-9 && abs(r.height - 50) < 1e-9)
    }
}

@Suite struct ArmChaseTests {
    /// Runs the chase at 60 ticks a second until it arrives; the positions it went through.
    func run(from start: Double, to target: Double, velocity: Double = 0, limit: Int = 600) -> [Double] {
        var p = start, v = velocity, path = [start]
        for _ in 0..<limit where p != target || v != 0 {
            (p, v) = ArmChase.step(position: p, velocity: v, target: target, dt: 1.0 / 60)
            path.append(p)
        }
        return path
    }

    @Test func reachesTheRecordInUnderASecond() {
        let path = run(from: 0, to: 24.3)
        #expect(path.last == 24.3)
        #expect(Double(path.count - 1) / 60 < 1.0)
    }

    @Test func neverOvershootsEitherWay() {
        for (a, b) in [(0.0, 24.3), (40.0, 0.0), (10.0, 10.5), (30.0, 29.2), (0.0, 46.0)] {
            let path = run(from: a, to: b)
            #expect(path.last == b)
            for (x, y) in zip(path, path.dropFirst()) {
                #expect(abs(b - y) <= abs(b - x) + 1e-12)                 // always closer
                #expect((b - y) * (b - a) >= -1e-12)                      // never past it
            }
        }
    }

    @Test func neverFasterThanTheTopSpeed() {
        let path = run(from: 0, to: 46)
        for (x, y) in zip(path, path.dropFirst()) {
            #expect(abs(y - x) <= ArmChase.topSpeed / 60 + 1e-9)
        }
    }

    @Test func startsGentlyAndEasesIn() {
        let path = run(from: 0, to: 24.3)
        let first = path[1] - path[0], later = path[10] - path[9], last = path[path.count - 1] - path[path.count - 2]
        #expect(first < later)          // gathers speed
        #expect(last < later / 4)       // and slows right down at the end
    }

    @Test func turnsRoundWhenTheTargetChanges() {
        // Swinging out toward the record at full speed, then sent back to rest.
        let path = run(from: 12, to: 0, velocity: ArmChase.topSpeed)
        #expect(path.last == 0)
        #expect(path[1] <= 12)          // no step further out first
    }

    @Test func aTinyGapLocksOn() {
        let r = ArmChase.step(position: 10.01, velocity: 0, target: 10, dt: 1.0 / 60)
        #expect(r.position == 10 && r.velocity == 0)
    }
}

@Suite struct CurtainSweepTests {
    /// Runs the sweep at 60 ticks a second until it arrives; where it went, and how fast.
    func run(from start: Double, to target: Double, velocity: Double = 0, ticks: Int = 600) -> [(p: Double, v: Double)] {
        var p = start, v = velocity, path = [(p: start, v: velocity)]
        for _ in 0..<ticks where p != target || v != 0 {
            (p, v) = CurtainSweep.step(position: p, velocity: v, target: target, dt: 1.0 / 60)
            path.append((p, v))
        }
        return path
    }

    @Test func closesInAboutTwoAndAHalfSecondsAndOpensQuicker() {
        let close = run(from: 0, to: 1), open = run(from: 1, to: 0)
        #expect(close.last!.p == 1 && open.last!.p == 0)
        let a = Double(close.count) / 60, b = Double(open.count) / 60
        #expect((2.2...2.9).contains(a), "closing takes \(a) s")
        #expect((1.8...2.4).contains(b) && b < a, "opening takes \(b) s")
    }

    @Test(arguments: [0.05, 0.3, 0.6, 0.95])
    func turnsRoundPartWayWithoutAJump(at: Double) {
        for (from, to) in [(0.0, 1.0), (1.0, 0.0)] {
            let out = run(from: from, to: to)
            let i = out.firstIndex { abs($0.p - from) >= at }!
            let back = run(from: out[i].p, to: from, velocity: out[i].v)
            #expect(back.last!.p == from)
            for (x, y) in zip(back, back.dropFirst()) {
                #expect(abs(y.p - x.p) <= 0.62 / 60 + 1e-9)       // no jump
                #expect((0...1).contains(y.p))
            }
            // It runs on for a moment, then comes back: no longer than a whole sweep that way.
            #expect(back.count < run(from: to, to: from).count + 20)
        }
    }

    @Test func staysPutOnTarget() {
        for t in [0.0, 1.0] {
            let s = CurtainSweep.step(position: t, velocity: 0, target: t, dt: 1.0 / 60)
            #expect(s.position == t && s.velocity == 0)
        }
    }
}
