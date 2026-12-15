import CoreGraphics
import Testing
@testable import TurntableCore

@Suite("Turntable layout")
struct TurntableGeometryTests {
    let g = TurntableGeometry(height: 300)

    @Test func stylusLandsOnTheOuterGrooves() {
        let d = g.distanceFromCenter(g.stylus(at: g.playAngle))
        #expect(abs(d - 0.37 * 300) < 0.01)
        #expect(d < g.recordRadius && d > g.labelRadius)
    }

    @Test func armRestsOffTheRecord() {
        #expect(g.distanceFromCenter(g.stylus(at: g.restAngle)) > g.platterRadius)
    }

    @Test func armSwingsClockwiseOntoTheRecord() {
        #expect(g.playAngle < g.restAngle)
        #expect(g.restAngle - g.playAngle < .pi / 2)
    }

    @Test func everythingFitsOnThePlinth() {
        let bounds = CGRect(origin: .zero, size: g.plinth)
        let platter = CGRect(x: g.recordCenter.x - g.platterRadius, y: g.recordCenter.y - g.platterRadius,
                             width: 2 * g.platterRadius, height: 2 * g.platterRadius)
        #expect(bounds.contains(platter))
        #expect(bounds.contains(g.stylus(at: g.restAngle)))
        #expect(bounds.contains(g.stylus(at: g.playAngle)))
    }

    @Test func thirtyThreeAndAThirdRPM() {
        #expect(abs(TurntableGeometry.secondsPerRevolution - 1.8) < 0.0001)
    }
}
