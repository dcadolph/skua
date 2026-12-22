import XCTest

@testable import Skua

final class FlightPlanTests: XCTestCase {
    // forecast builds a fixture whose condition string says Clear while the rate says rain.
    private func forecast(precipMM: Double, hourlyPrecipMM: Double, hourlyProb: Int) -> Forecast {
        let now = Date()
        let current = Current(
            time: now, condition: "Clear", tempC: 22, apparentTempC: 22, precipMM: precipMM,
            windKph: 8, humidity: 80, windDirDeg: 180, uvIndex: 1, pressureHPa: 1012,
            dewPointC: 18, visibilityKm: 10, windGustKph: 12, cloudCover: 90, isDay: true)
        let hourly = (1...6).map { i in
            HourlyPoint(
                time: now.addingTimeInterval(Double(i) * 3600), condition: "Clear", tempC: 22,
                apparentTempC: 22, precipMM: hourlyPrecipMM, windKph: 8, windGustKph: nil,
                windDirDeg: nil, humidity: nil, pressureHPa: nil, dewPointC: nil, cloudCover: nil, uvIndex: nil,
                precipProb: hourlyProb)
        }
        let daily = DailyPoint(
            date: now, sunrise: now.addingTimeInterval(-6 * 3600),
            sunset: now.addingTimeInterval(6 * 3600), condition: "Clear", highC: 25, lowC: 18,
            apparentHighC: nil, apparentLowC: nil, uvIndexMax: 5, precipSumMM: nil,
            windMaxKph: nil, windGustMaxKph: nil, daylightSec: nil, precipProb: 20)
        return Forecast(
            source: "test", location: Location(lat: 30.27, lon: -97.74), moon: nil,
            yesterday: nil, current: current, minutely: nil, hourly: hourly, daily: [daily])
    }

    // testRainingNowOverridesClearCondition checks a clear condition string with a
    // rainy rate never reads as a quiet day.
    func testRainingNowOverridesClearCondition() {
        let wet = forecast(precipMM: 2, hourlyPrecipMM: 1, hourlyProb: 80)
        let text = FlightPlan.summary(for: wet)
        XCTAssertFalse(text.contains("A quiet day"), text)
        XCTAssertTrue(text.contains("rain"), text)
    }

    // testRainingNowNamesWhenItStops checks a dry hour ahead is named.
    func testRainingNowNamesWhenItStops() {
        let letsUp = forecast(precipMM: 2, hourlyPrecipMM: 0, hourlyProb: 5)
        let text = FlightPlan.summary(for: letsUp)
        XCTAssertTrue(text.contains("raining now"), text)
        XCTAssertTrue(text.contains("lets up"), text)
    }

    // falling builds a mild gray forecast whose hours after now are the given
    // conditions at a 70% chance, dry before and after them.
    private func falling(_ conditions: [String?], now sky: String = "Mostly Cloudy", mm: Double = 0.4) -> Forecast {
        let base = forecast(precipMM: 0, hourlyPrecipMM: 0, hourlyProb: 5)
        let c = base.current
        let hourly = (conditions + [nil, nil]).enumerated().map { i, name in
            HourlyPoint(
                time: c.time.addingTimeInterval(Double(i + 1) * 3600), condition: name ?? "Cloudy", tempC: 15,
                apparentTempC: 15, precipMM: name == nil ? 0 : mm, windKph: 8, windGustKph: nil, windDirDeg: nil,
                humidity: nil, pressureHPa: nil, dewPointC: nil, cloudCover: 90, uvIndex: nil,
                precipProb: name == nil ? 5 : 70)
        }
        let current = Current(
            time: c.time, condition: sky, tempC: 15, apparentTempC: 15, precipMM: 0, windKph: 8, humidity: 80,
            windDirDeg: 180, uvIndex: 1, pressureHPa: 1012, dewPointC: 10, visibilityKm: 10, windGustKph: 12,
            cloudCover: 90, isDay: true)
        return Forecast(
            source: "test", location: base.location, moon: nil, yesterday: nil, current: current, minutely: nil,
            hourly: hourly, daily: base.daily)
    }

    // clock names the hour a number of hours after a forecast's now.
    private func clock(_ fc: Forecast, _ hours: Int) -> String { fc.hourly[hours - 1].time.placeHour }

    // testHeadlineNamesWhatFalls checks each kind of weather by name, and that only
    // rain and storms leave dry hours before them.
    func testHeadlineNamesWhatFalls() {
        let words = [
            "Rain": "rain", "Heavy Rain": "heavy rain", "Thunderstorms": "thunderstorms", "Snow": "snow",
            "Heavy Snow": "heavy snow", "Sleet": "sleet", "Freezing Rain": "freezing rain",
        ]
        for (condition, name) in words {
            let fc = falling([nil, nil, condition])
            let dry = ["Rain", "Heavy Rain", "Thunderstorms"].contains(condition) ? "dry " : ""
            XCTAssertEqual(
                FlightPlan.summary(for: fc),
                "Mostly cloudy now, \(name) by \(clock(fc, 3)). The \(dry)hours before it are the ones to use.")
        }
    }

    // testHeadlineNamesTheTurn checks a spell that gets worse names both, and one that
    // eases names only the first.
    func testHeadlineNamesTheTurn() {
        let worse = falling([nil, "Rain", "Rain", "Freezing Rain"])
        XCTAssertTrue(
            FlightPlan.summary(for: worse).contains("now, rain by \(clock(worse, 2)), freezing rain by \(clock(worse, 4))."),
            FlightPlan.summary(for: worse))
        let eases = falling([nil, "Freezing Rain", "Rain"])
        XCTAssertEqual(
            FlightPlan.summary(for: eases),
            "Mostly cloudy now, freezing rain by \(clock(eases, 2)). The hours before it are the ones to use.")
        // A break between them makes two spells, and the headline is about the first.
        let apart = falling([nil, "Rain", nil, "Freezing Rain"])
        XCTAssertFalse(FlightPlan.summary(for: apart).contains("freezing"), FlightPlan.summary(for: apart))
    }

    // testFrozenDaysNeverSayRain checks no headline, stop, or read calls snow, sleet,
    // or ice rain, or says it clears.
    func testFrozenDaysNeverSayRain() {
        for condition in ["Snow", "Heavy Snow", "Sleet", "Freezing Rain", "Flurries"] {
            for sky in ["Mostly Cloudy", condition] {
                let fc = falling([nil, condition, condition], now: sky)
                let stops = FlightPlan.stops(for: fc).filter { $0.starts != nil || $0.ends != nil }
                XCTAssertEqual(stops.count, condition == "Flurries" ? 0 : 2, condition)
                let words = [FlightPlan.summary(for: fc)] + stops.flatMap { s in
                    let brief = FlightPlan.brief(for: s)
                    return [s.title, s.detail ?? "", brief.label, brief.sub]
                }
                for text in words {
                    let rest = text.lowercased().replacingOccurrences(of: "freezing rain", with: "")
                    for word in ["rain", "dry", "clears"] { XCTAssertFalse(rest.contains(word), text) }
                }
            }
        }
    }

    // testFlurriesAreNoStop checks a few flakes make no stop and give no advice to hurry.
    func testFlurriesAreNoStop() {
        let fc = falling([nil, "Flurries"])
        XCTAssertEqual(FlightPlan.summary(for: fc), "Mostly cloudy now, a few flakes by \(clock(fc, 2)).")
        XCTAssertFalse(FlightPlan.stops(for: fc).contains { $0.title.contains("Flurries") || $0.starts != nil })
        let later = falling([nil, "Heavy Snow"], now: "Flurries")
        XCTAssertTrue(FlightPlan.summary(for: later).hasPrefix("Flurries now, heavy snow by"), FlightPlan.summary(for: later))
    }

    // testFallingNow checks the headline names what is coming down and when it lets up.
    func testFallingNow() {
        let snow = falling(["Snow"], now: "Snow")
        XCTAssertEqual(
            FlightPlan.summary(for: snow),
            "It's snowing now, and it lets up around \(clock(snow, 2)). Worth waiting for if you can.")
        XCTAssertTrue(FlightPlan.summary(for: falling(["Rain"], now: "Freezing Rain")).hasPrefix("Freezing rain now, and"))
        XCTAssertTrue(FlightPlan.summary(for: falling(["Rain"], now: "Thunderstorms")).hasPrefix("It's storming now, and"))
    }

    // testStaysNamesThePartOfTheDay checks rain with no end names its own part of the
    // day, and none overnight.
    func testStaysNamesThePartOfTheDay() {
        for (hour, part) in [(7, "morning"), (14, "afternoon"), (19, "evening")] {
            XCTAssertEqual(
                Falling.rain.stays(hour: hour),
                "It's raining now, and the \(part) stays wet. A good day for a proper jacket.")
        }
        XCTAssertEqual(
            Falling.rain.stays(hour: 2), "It's raining now and it's staying. Keep a proper jacket by the door.")
        XCTAssertEqual(Falling.ice.stays(hour: 7), "Freezing rain now. Stay off the road if you can.")
        XCTAssertEqual(Falling.snow.stays(hour: 7), "It's snowing now.")
    }

    // testStartClock checks an event off the hour keeps its minutes.
    func testStartClock() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let hour = Date(timeIntervalSince1970: 1_796_842_800)
        let onHour = hour.startClock(in: zone)
        XCTAssertFalse(onHour.contains(":"), onHour)
        XCTAssertTrue(hour.addingTimeInterval(1800).startClock(in: zone).contains(":30"))
        XCTAssertTrue(hour.addingTimeInterval(33 * 60).startClock(in: zone).contains(":33"))
    }

    // testPeakTile checks only real heat is worth hiding from.
    func testPeakTile() {
        let want = [
            (49, "Warmest", "still cold"), (50, "Warmest", "the warm part"), (84, "Warmest", "the warm part"),
            (85, "Peak", "find shade"), (94, "Peak", "find shade"), (95, "Peak", "hide"),
        ]
        for (degrees, label, words) in want {
            let c = (Double(degrees) - 32) / 1.8
            XCTAssertEqual(FlightPlan.peakTile(c, imperial: true).label, label)
            XCTAssertEqual(FlightPlan.peakTile(c, imperial: true).sub, "\(degrees)°, \(words)")
        }
        XCTAssertEqual(FlightPlan.peakTile(6, imperial: false).sub, "6°, still cold")
    }

    // testStopTiles checks a likely start sounds surer, and an end never says it twice.
    func testStopTiles() {
        let stop = { (falling: Falling, rough: Bool) in
            FlightPlan.brief(for: Waypoint(
                at: Date(), isNow: false, icon: "", tint: .clear, title: "", detail: nil, starts: falling, rough: rough)).sub
        }
        XCTAssertEqual(stop(.sleet, false), "could sleet")
        XCTAssertEqual(stop(.sleet, true), "sleet")
        XCTAssertEqual(FlightPlan.stops(for: falling([nil, "Sleet"])).first { $0.starts != nil }?.rough, true)
        for (condition, label) in ["Sleet": "Sleet ends", "Heavy Snow": "Snow ends", "Freezing Rain": "Ice ends"] {
            let end = FlightPlan.stops(for: falling([nil, condition])).first { $0.ends != nil }
            let brief = end.map(FlightPlan.brief)
            XCTAssertEqual(brief?.label, label)
            XCTAssertEqual(brief?.sub, "mind the roads")
        }
    }

    // testStopsEndTheirOwnWay checks rain clears, snow ends, and ice warns about the road.
    func testStopsEndTheirOwnWay() throws {
        let ends = { (condition: String) in
            try XCTUnwrap(FlightPlan.stops(for: self.falling([nil, condition])).first { $0.ends != nil })
        }
        XCTAssertEqual(try ends("Rain").title, "Rain clears")
        XCTAssertEqual(try ends("Thunderstorms").title, "Storms clear")
        XCTAssertEqual(try ends("Heavy Snow").title, "Snow ends")
        XCTAssertEqual(try ends("Freezing Rain").title, "Freezing rain ends")
        XCTAssertEqual(
            FlightPlan.take(for: try ends("Freezing Rain")),
            "It's done falling, not done being slick. Give the road time.")
    }

    // testDryHintNamesTheSky checks a dry window only reads as clear under little cloud.
    func testDryHintNamesTheSky() {
        func hour(_ cloud: Int?, _ condition: String = "Clear") -> HourlyPoint {
            HourlyPoint(
                time: Date(), condition: condition, tempC: 16, apparentTempC: nil, precipMM: 0, windKph: 8,
                windGustKph: nil, windDirDeg: nil, humidity: nil, pressureHPa: nil, dewPointC: nil,
                cloudCover: cloud, uvIndex: nil, precipProb: 5)
        }
        XCTAssertEqual(dryHint([hour(16), hour(18)]), "clear skies")
        XCTAssertEqual(dryHint([hour(20), hour(60)]), "dry, some cloud")
        XCTAssertEqual(dryHint([hour(78), hour(96)]), "dry, full cloud")
        XCTAssertEqual(dryHint([hour(10, "Fog")]), "dry, foggy")
        XCTAssertEqual(dryHint([hour(nil)]), "dry")
        XCTAssertEqual(dryHint([]), "dry")
    }
}
