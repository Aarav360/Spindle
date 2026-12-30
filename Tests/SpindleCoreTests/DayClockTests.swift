import Foundation
import Testing
@testable import SpindleCore

@Suite struct DayClockTests {
    @Test func aDayTakesTenMinutesAndJoinsUp() {
        #expect(DayClock.hour(at: 0) == 17)
        #expect(abs(DayClock.hour(at: 599.999) - 17) < 0.001)
        #expect(DayClock.hour(at: 600) == 17)
        #expect(abs(DayClock.hour(at: 6000 + 75) - DayClock.hour(at: 75)) < 1e-9)
        #expect((0...24).contains(DayClock.hour(at: -5)))
    }

    @Test func everyHourComesOnceAndCanBeFound() {
        for quarter in 0..<96 {
            let hour = Double(quarter) / 4
            let second = DayClock.second(atHour: hour)
            #expect((0..<DayClock.loop).contains(second))
            #expect(abs(DayClock.hour(at: second) - hour) < 1e-6, "\(hour)")
        }
    }

    @Test func sunriseAndSunsetGetExtraTime() {
        func seconds(_ from: Double, _ to: Double) -> Double { DayClock.second(atHour: to) - DayClock.second(atHour: from) }
        let fair = DayClock.loop / 24   // seconds an hour would take if all were alike
        #expect(seconds(17, 19) > 2 * fair * 1.9)
        #expect(seconds(5, 7) > 2 * fair * 1.3)
        #expect(seconds(22, 24) < 2 * fair)
    }

    /// Nothing may jump from one moment to the next, round the join included.
    @Test func theLightNeverJumps() {
        func numbers(_ s: Double) -> [Double] {
            let l = DayLight(hour: DayClock.hour(at: s))
            return [l.top, l.mid, l.low, l.sunColour, l.skyColour].flatMap { [$0.x, $0.y, $0.z] }
                + [l.lamps, l.left / 20, l.right / 15.5, l.dome, l.look, l.day, l.sun.x, l.sun.y, l.moon.x, l.moon.y]
        }
        var last = numbers(0)
        for tick in 1...6000 {
            let now = numbers(Double(tick) / 10)
            #expect(zip(last, now).allSatisfy { abs($0 - $1) < 0.01 }, "at \(Double(tick) / 10) s")
            last = now
        }
    }

    @Test func theSunAndMoonTakeTurnsFromEdgeToEdge() {
        let rise = DayLight(hour: 6), noon = DayLight(hour: 12), set = DayLight(hour: 18), midnight = DayLight(hour: 0)
        #expect(abs(rise.sun.x - 0.19) < 0.001 && abs(set.sun.x - 0.795) < 0.001)
        #expect(noon.sun.y < 0.1 && midnight.moon.y < 0.1)
        #expect(noon.moon.y > 0.8 && midnight.sun.y > 0.8)   // behind the bench
        #expect(abs(set.moon.x - rise.sun.x) < 1e-9)         // the moon comes up where the sun did
    }

    @Test func theMacsClockGivesTheHour() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        func hour(_ iso: String) throws -> Double { SkyTime.hour(of: try Date(iso, strategy: .iso8601), calendar: calendar) }
        #expect(try hour("2026-12-30T17:30:00Z") == 12.5)   // five hours behind in winter
        #expect(try hour("2026-07-01T17:30:00Z") == 13.5)   // four in summer
        #expect(try hour("2026-12-30T05:00:00Z") == 0)
        #expect(try abs(hour("2026-12-31T04:59:59Z") - 24) < 0.001)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Kolkata"))
        #expect(try hour("2026-12-30T00:30:00Z") == 6)
    }

    @Test func lampsCarryTheNightAndTheSunTheDay() {
        let noon = DayLight(hour: 12), midnight = DayLight(hour: 0)
        #expect(midnight.lamps == 1 && midnight.sunColour == .zero)
        #expect(noon.lamps < 0.1 && noon.sunColour.x == 1)
        #expect(DayLight(hour: 8).left > DayLight(hour: 8).right)
        #expect(DayLight(hour: 16).right > DayLight(hour: 16).left)
    }
}
