import CoreGraphics
import Foundation
import Testing
@testable import TurntableCore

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

    @Test func stepsGoEitherWay() {
        #expect(ArmPlan.steps(from: 2, to: 5) == [2, 3, 4, 5])
        #expect(ArmPlan.steps(from: 5, to: 2) == [5, 4, 3, 2])
        #expect(ArmPlan.steps(from: 3, to: 3) == [3])
    }
}

@Suite struct CoverageTests {
    let record = CGRect(x: 100, y: 100, width: 200, height: 100)

    @Test func oneBigWindowCovers() {
        #expect(Coverage.isCovered(record, by: [CGRect(x: 0, y: 0, width: 1000, height: 1000)]))
    }

    @Test func twoWindowsSideBySideCover() {
        let left = CGRect(x: 50, y: 50, width: 150, height: 300)
        let right = CGRect(x: 200, y: 50, width: 150, height: 300)
        #expect(Coverage.isCovered(record, by: [left, right]))
    }

    @Test func aPartlyVisibleRecordIsNotCovered() {
        #expect(!Coverage.isCovered(record, by: [CGRect(x: 0, y: 0, width: 250, height: 1000)]))
    }

    @Test func noWindowsMeansVisible() {
        #expect(!Coverage.isCovered(record, by: []))
        #expect(!Coverage.isCovered(record, by: [CGRect(x: 900, y: 900, width: 10, height: 10)]))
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
