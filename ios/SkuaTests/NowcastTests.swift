import XCTest

@testable import Skua

final class NowcastTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // forecast builds a fixture with a condition, a rate, a minute series, and
    // an optional 15-minute series.
    private func forecast(_ condition: String = "Cloudy", precipMM: Double = 0, minutes: [MinutePoint]? = nil,
                          minutely: [MinutelyPoint]? = nil) -> Forecast {
        let current = Current(
            time: now, condition: condition, tempC: 15, apparentTempC: 14, precipMM: precipMM,
            windKph: 10, humidity: 70, windDirDeg: 0, uvIndex: 2, pressureHPa: 1013,
            dewPointC: 9, visibilityKm: 20, windGustKph: 20, cloudCover: 90, isDay: true)
        return Forecast(
            source: "test", location: Location(lat: 34.69, lon: 135.5), moon: nil, yesterday: nil,
            current: current, minutely: minutely, hourly: [], daily: [], minutes: minutes)
    }

    // minutes builds an hour of minutes, wet at the given intensity and chance
    // from start up to stop, in minutes from now.
    private func minutes(wet rate: Double, from start: Int, to stop: Int, chance: Double = 1,
                         kind: String = "rain") -> [MinutePoint] {
        (0..<61).map { i in
            let wet = i >= start && i < stop
            return MinutePoint(time: now.addingTimeInterval(Double(i) * 60), mmPerHour: wet ? rate : 0,
                               chance: wet ? chance : 0, kind: wet ? kind : "none")
        }
    }

    // testDryHour checks an hour of zeros reads dry through the hour.
    func testDryHour() {
        let fc = forecast(minutes: minutes(wet: 0, from: 0, to: 0))
        XCTAssertEqual(Nowcast.short(fc, now: now), "Dry for the next hour")
        XCTAssertNil(RainAlert.plan(fc, now: now))
        XCTAssertFalse(Nowcast.hasPrecip(fc, now: now))
    }

    // testRainStartsAndStops checks the countdown, the stop, and the alert
    // built from them.
    func testRainStartsAndStops() {
        let fc = forecast(minutes: minutes(wet: 2.0, from: 12, to: 16))
        XCTAssertEqual(Nowcast.outlook(fc, now: now),
                       .starts(at: now.addingTimeInterval(12 * 60), stops: now.addingTimeInterval(16 * 60)))
        XCTAssertEqual(Nowcast.short(fc, now: now), "Rain in 12 min")
        let plan = RainAlert.plan(fc, now: now)
        XCTAssertEqual(plan?.fire, now.addingTimeInterval(7 * 60))
        XCTAssertEqual(plan?.title, "Rain soon")
        XCTAssertEqual(plan?.body, "Rain starting around \(now.addingTimeInterval(12 * 60).placeTime) and lasting about 4 minutes.")
    }

    // testRainSoonerThanLeadFiresNow checks a start inside the lead alerts at once.
    func testRainSoonerThanLeadFiresNow() {
        let fc = forecast(minutes: minutes(wet: 1.0, from: 3, to: 61))
        let plan = RainAlert.plan(fc, now: now)
        XCTAssertEqual(plan?.fire, now)
        XCTAssertEqual(plan?.body.hasSuffix("still falling at \(now.addingTimeInterval(60 * 60).placeTime)."), true)
    }

    // testTraceIsNotRain checks a trace under a dry sky stays dry, as the
    // phone's rain call reads it.
    func testTraceIsNotRain() {
        let fc = forecast(minutes: minutes(wet: 0.3, from: 10, to: 40))
        XCTAssertEqual(Nowcast.short(fc, now: now), "Dry for the next hour")
        XCTAssertNil(RainAlert.plan(fc, now: now))
    }

    // testRainingNowNeverAlerts checks rain already falling gets no start alert.
    func testRainingNowNeverAlerts() {
        let fc = forecast("Drizzle", precipMM: 0.3, minutes: minutes(wet: 0.3, from: 0, to: 20))
        XCTAssertEqual(Nowcast.outlook(fc, now: now), .falling(stops: now.addingTimeInterval(20 * 60)))
        XCTAssertEqual(Nowcast.short(fc, now: now), "Rain stops in 20 min")
        XCTAssertNil(RainAlert.plan(fc, now: now))
    }

    // testSnowWord checks the minute series' type names what falls.
    func testSnowWord() {
        let fc = forecast(minutes: minutes(wet: 1.0, from: 30, to: 45, kind: "snow"))
        XCTAssertEqual(Nowcast.short(fc, now: now), "Snow in 30 min")
    }

    // testQuarterHourFallback checks the 15-minute series spreads over its
    // minutes when there is no minute series, and that the model series reads
    // as unknown on every surface, never as dry or as a coming rain.
    func testQuarterHourFallback() {
        let fc = forecast(minutely: (0..<4).map {
            MinutelyPoint(time: now.addingTimeInterval(Double($0) * 900), precipMM: $0 == 2 ? 0.5 : 0)
        })
        let points = Nowcast.series(fc, now: now)
        XCTAssertEqual(points.count, 60)
        XCTAssertEqual(points[30].mmPerHour, 2, accuracy: 1e-9)
        XCTAssertTrue(points.allSatisfy { $0.chance == 0 })
        XCTAssertEqual(Nowcast.outlook(fc, now: now), .unknown)
        XCTAssertNil(Nowcast.short(fc, now: now))
        XCTAssertNil(RainAlert.plan(fc, now: now))
        XCTAssertNil(RainActivity.plan(fc, now: now))
        XCTAssertNil(Nowcast.wetWindow(fc, now: now))
        XCTAssertFalse(Nowcast.hasPrecip(fc, now: now))
        XCTAssertNil(RainCall.make(fc, now: now))
    }

    // testStrongButUnlikelyIsNotRain checks heavy minutes at a low chance, the
    // 2026-12-11 case of a "rain soon" alert at a ten percent chance, read dry
    // on every surface.
    func testStrongButUnlikelyIsNotRain() {
        let fc = forecast(minutes: minutes(wet: 4.0, from: 10, to: 40, chance: 0.1))
        XCTAssertEqual(Nowcast.outlook(fc, now: now), .dry(through: now.addingTimeInterval(3600)))
        XCTAssertEqual(Nowcast.short(fc, now: now), "Dry for the next hour")
        XCTAssertNil(RainAlert.plan(fc, now: now))
        XCTAssertNil(RainActivity.plan(fc, now: now))
        XCTAssertNil(Nowcast.wetWindow(fc, now: now))
        XCTAssertFalse(Nowcast.hasPrecip(fc, now: now))
        XCTAssertEqual(RainCall.make(fc, now: now), "Dry next 60m")
    }

    // testStrongAndLikelyStarts checks heavy minutes at a high chance start the
    // rain at the first likely minute, after unlikely minutes before it.
    func testStrongAndLikelyStarts() {
        var mins = minutes(wet: 4.0, from: 5, to: 30, chance: 0.2)
        for i in 18..<30 {
            mins[i] = MinutePoint(time: mins[i].time, mmPerHour: 4.0, chance: 0.8, kind: "rain")
        }
        let fc = forecast(minutes: mins)
        XCTAssertEqual(Nowcast.outlook(fc, now: now),
                       .starts(at: now.addingTimeInterval(18 * 60), stops: now.addingTimeInterval(30 * 60)))
        XCTAssertEqual(Nowcast.short(fc, now: now), "Rain in 18 min")
        XCTAssertEqual(RainAlert.plan(fc, now: now)?.fire, now.addingTimeInterval(13 * 60))
        XCTAssertEqual(RainCall.make(fc, now: now), "Rain ~18m")
    }

    // testLikelyAtHalf checks a chance of exactly one half counts as likely.
    func testLikelyAtHalf() {
        let fc = forecast(minutes: minutes(wet: 1.0, from: 20, to: 25, chance: Nowcast.likelyChance))
        XCTAssertEqual(Nowcast.outlook(fc, now: now),
                       .starts(at: now.addingTimeInterval(20 * 60), stops: now.addingTimeInterval(25 * 60)))
    }

    // testNoNowcast checks a forecast without either series has nothing to say.
    func testNoNowcast() {
        let fc = forecast()
        XCTAssertEqual(Nowcast.outlook(fc, now: now), .unknown)
        XCTAssertNil(Nowcast.short(fc, now: now))
    }

    // testBonxieArt checks the Swift rule picks the core's pictures.
    func testBonxieArt() {
        func art(_ c: String, precip: Double = 0, feels: Double = 15, day: Bool = true) -> String {
            BonxieArt.name(condition: c, precipMM: precip, apparentC: feels, windKph: 10, gustKph: 20, isDay: day)
        }
        XCTAssertEqual(art("Thunderstorms"), "")
        XCTAssertEqual(art("Drizzle"), "rain")
        XCTAssertEqual(art("Cloudy", precip: 0.6), "rain")
        XCTAssertEqual(art("Heavy Snow"), "cold")
        XCTAssertEqual(art("Foggy"), "fog")
        XCTAssertEqual(art("Clear", feels: 35), "hot")
        XCTAssertEqual(art("Clear", feels: -3), "cold")
        XCTAssertEqual(art("Mostly Cloudy", day: false), "night")
        XCTAssertEqual(art("Windy"), "clear")
    }
}
