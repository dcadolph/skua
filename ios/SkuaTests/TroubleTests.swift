import XCTest

@testable import Skua

// TroubleTests covers what Flight Plan says when every daylight hour left has a hazard.
final class TroubleTests: XCTestCase {
    // top is the start of an hour a little ahead of now, so every hour is still to come.
    private let top = Date(timeIntervalSince1970: ((Date().timeIntervalSince1970 / 3600).rounded(.up) + 1) * 3600)
    private var savedUnits: Any?

    override func setUp() {
        super.setUp()
        savedUnits = UserDefaults.standard.object(forKey: "skua.imperial")
        UserDefaults.standard.set(true, forKey: "skua.imperial")
    }

    override func tearDown() {
        UserDefaults.standard.set(savedUnits, forKey: "skua.imperial")
        super.tearDown()
    }

    // hour builds one forecast hour, offset hours after top.
    private func hour(
        _ offset: Int, _ condition: String, chance: Int, mm: Double = 0, feels: Double = 21, temp: Double = 20
    ) -> HourlyPoint {
        HourlyPoint(
            time: top.addingTimeInterval(Double(offset) * 3600), condition: condition, tempC: temp,
            apparentTempC: feels, precipMM: mm, windKph: 8, windGustKph: 12, windDirDeg: nil, humidity: nil,
            pressureHPa: nil, dewPointC: nil, cloudCover: nil, uvIndex: nil, precipProb: chance)
    }

    // storms builds an hour of thunder for each chance.
    private func storms(_ chances: Int...) -> [HourlyPoint] {
        chances.enumerated().map { hour($0.offset, "Thunderstorms", chance: $0.element) }
    }

    // forecast wraps hours in a day whose sun sets sunset hours after top.
    private func forecast(_ hours: [HourlyPoint], sunset: Double = 9) -> Forecast {
        let now = Date()
        return Forecast(
            source: "test", location: Location(lat: 30.3, lon: -97.7), moon: nil, yesterday: nil,
            current: Current(
                time: now, condition: "Cloudy", tempC: 18, apparentTempC: 18, precipMM: 0, windKph: 8, humidity: 70,
                windDirDeg: 180, uvIndex: 1, pressureHPa: 1012, dewPointC: 10, visibilityKm: 10, windGustKph: 12,
                cloudCover: 60, isDay: true),
            minutely: nil, hourly: hours,
            daily: [day(now, sunrise: now.addingTimeInterval(-3600), sunset: top.addingTimeInterval(sunset * 3600))])
    }

    // day builds one daily row.
    private func day(_ date: Date, sunrise: Date, sunset: Date, condition: String = "Clear", chance: Int = 0) -> DailyPoint {
        DailyPoint(
            date: date, sunrise: sunrise, sunset: sunset, condition: condition, highC: 20, lowC: 12, apparentHighC: nil,
            apparentLowC: nil, uvIndexMax: 3, precipSumMM: nil, windMaxKph: nil, windGustMaxKph: nil, daylightSec: nil,
            precipProb: chance)
    }

    // pick is the stop for a set of hours.
    private func pick(_ hours: [HourlyPoint], file: StaticString = #filePath, line: UInt = #line) throws -> Waypoint {
        try XCTUnwrap(FlightPlan.bestHour(for: forecast(hours)), file: file, line: line)
    }

    // clock reports whether a line names an hour of the day.
    private func clock(_ s: String) -> Bool {
        s.range(of: #"\d ?[AP]M|\d:\d\d"#, options: .regularExpression) != nil
    }

    // testFlatRange checks a range that rounds to one number shows one, in each unit.
    func testFlatRange() {
        let (lo, hi) = ((74.6 - 32) / 1.8, (75.4 - 32) / 1.8)
        XCTAssertEqual(tempRange(f(lo), f(hi), joint: "–"), "75°")
        UserDefaults.standard.set(false, forKey: "skua.imperial")
        XCTAssertEqual(tempRange(f(lo), f(hi)), "24°")
        XCTAssertEqual(tempRange(f(23.4), f(23.6)), "23° to 24°")
        UserDefaults.standard.set(true, forKey: "skua.imperial")
        XCTAssertEqual(tempRange(f(23.4), f(23.6)), "74°", "flat in Fahrenheit and not in Celsius")
    }

    // testLeastRisky checks the lowest chance wins over comfort, and what is said of it.
    func testLeastRisky() throws {
        var hours = storms(60, 45, 30, 55)
        hours[2] = hour(2, "Thunderstorms", chance: 30, feels: 33, temp: 31)
        let p = try pick(hours)
        XCTAssertEqual(p.at, hours[2].time)
        XCTAssertEqual(p.trouble, .risky(.storm, chance: 30, at: hours[2].time))
        XCTAssertTrue(FlightPlan.brief(for: p) == ("Least risky", "30% thunder"))
        let line = "If you have to go out, \(p.at.placeHour) has the lowest chance of thunder, 30%. Keep a roof in reach."
        XCTAssertEqual(FlightPlan.take(for: p), line)
        XCTAssertEqual(FlightPlan.summary(for: forecast(hours)), line)
    }

    // testEqualChances checks the milder hazard wins a tie, then comfort does.
    func testEqualChances() throws {
        let mixed = [hour(0, "Thunderstorms", chance: 40), hour(1, "Heavy Rain", chance: 40, feels: 10), hour(2, "Freezing Rain", chance: 40)]
        XCTAssertEqual(try pick(mixed).trouble, .risky(.downpour, chance: 40, at: mixed[1].time))
        let same = [hour(0, "Thunderstorms", chance: 40, feels: 10), hour(1, "Thunderstorms", chance: 40)]
        XCTAssertEqual(try pick(same).at, same[1].time)
    }

    // testStayIn checks no hour is named anywhere when every hour is Rough.
    func testStayIn() throws {
        let fc = forecast(storms(50, 70, 60, 55))
        let p = try XCTUnwrap(FlightPlan.bestHour(for: fc))
        XCTAssertEqual(p.trouble, .stayIn(.storm))
        XCTAssertFalse(p.namesHour)
        XCTAssertEqual(p.headline, "Stay in, storms likely")
        XCTAssertTrue(FlightPlan.brief(for: p) == ("Outside", "storms likely"))
        let line = "No good hour outside today. Storms are likely right up to dark, so stay in if you can."
        XCTAssertEqual(FlightPlan.take(for: p), line)
        XCTAssertEqual(FlightPlan.summary(for: fc), line)
        let r = try XCTUnwrap(MetricReader.read(.bestHour, fc, at: Date()))
        XCTAssertEqual(r.value, "Stay in")
        XCTAssertEqual(r.spoken, "Stay in, storms likely")
        for s in [line, p.title, p.headline, r.value, r.short, r.detail ?? "", r.corner, r.inline, r.inlineShort ?? "", r.label] {
            XCTAssertFalse(clock(s), s)
        }
        XCTAssertTrue(FlightPlan.keyMoments(for: fc).contains { $0.trouble == .stayIn(.storm) }, "the tile keeps its place")
    }

    // testComplicationNamesTheRisk checks the watch shows the hour with its chance.
    func testComplicationNamesTheRisk() throws {
        let hours = storms(60, 35)
        let r = try XCTUnwrap(MetricReader.read(.bestHour, forecast(hours), at: Date()))
        XCTAssertEqual(r.value, hours[1].time.placeHour)
        XCTAssertEqual(r.detail, "35% thunder")
        XCTAssertEqual(r.corner, "\(r.value), 35%", "the corner has no room for the word")
        XCTAssertEqual(r.symbol, Falling.storm.icon)
    }

    // testAFreeHourWins checks one hour under the line keeps the usual pick.
    func testAFreeHourWins() throws {
        let hours = storms(60, 60, 20, 60)
        let p = try pick(hours)
        XCTAssertNil(p.trouble)
        XCTAssertEqual(p.at, hours[2].time)
        XCTAssertEqual(p.icon, "figure.walk")
    }

    // testOtherHazards checks each hazard's words when it is likely all day.
    func testOtherHazards() throws {
        let cases = [
            ("Heavy Rain", "heavy rain likely", "Heavy rain is"), ("Freezing Rain", "ice likely", "Ice is"),
            ("Heavy Snow", "heavy snow likely", "Heavy snow is"),
        ]
        for (sky, small, opening) in cases {
            let p = try pick([hour(0, sky, chance: 60), hour(1, sky, chance: 60)])
            XCTAssertEqual(FlightPlan.brief(for: p).sub, small)
            XCTAssertTrue(FlightPlan.take(for: p).contains("\(opening) likely right up to dark"), sky)
        }
    }

    // testRoughLines checks each hazard turns from risky to staying in at the grade's line.
    func testRoughLines() throws {
        for (sky, line) in [("Thunderstorms", 50), ("Freezing Rain", 50), ("Heavy Snow", 50), ("Heavy Rain", 60)] {
            XCTAssertEqual(try pick([hour(0, sky, chance: line - 1)]).trouble?.staysIn, false, sky)
            XCTAssertEqual(try pick([hour(0, sky, chance: line)]).trouble?.staysIn, true, sky)
        }
    }

    // testTroubleBeatsHeat checks a stormy hot day says to stay in, not which hour is coolest.
    func testTroubleBeatsHeat() throws {
        let p = try pick((0..<4).map { hour($0, "Thunderstorms", chance: 60, feels: 40, temp: 36) })
        XCTAssertEqual(p.trouble, .stayIn(.storm))
        XCTAssertEqual(p.title, "Stay in")
    }

    // testCommonestHazard checks staying in names the hazard of the most hours.
    func testCommonestHazard() throws {
        let ice = (0..<3).map { hour($0, "Freezing Rain", chance: 60) }
        XCTAssertEqual(try pick(ice + [hour(3, "Thunderstorms", chance: 60), hour(4, "Thunderstorms", chance: 60)]).trouble, .stayIn(.ice))
        XCTAssertEqual(try pick([ice[0], hour(1, "Thunderstorms", chance: 60)]).trouble, .stayIn(.storm), "a tie goes to the worse")
    }

    // testNoPraiseInTheWet checks a likely wet pick shows its chance and no praise.
    func testNoPraiseInTheWet() throws {
        for (sky, words) in [("Rain", "70% rain"), ("Snow", "70% snow"), ("Sleet", "70% sleet")] {
            let p = try pick([hour(0, sky, chance: 70, mm: 0.3)])
            XCTAssertNil(p.trouble, sky)
            XCTAssertEqual(p.title, "Window", sky)
            XCTAssertEqual(p.detail, "68°, \(words)")
        }
        let dry = try pick([hour(0, "Cloudy", chance: 0)])
        XCTAssertEqual(dry.title, "Best")
    }

    // testAfterDark checks nothing is picked once the daylight is gone.
    func testAfterDark() {
        XCTAssertNil(FlightPlan.bestHour(for: forecast(storms(60, 60), sunset: -0.5)))
    }

    // testWeek checks a day to stay in names no hour and is never the pick of the week.
    func testWeek() throws {
        let start = PlaceClock.calendar.startOfDay(for: Date())
        let at = { (day: Int, hour: Int) in start.addingTimeInterval(Double(day * 24 + hour) * 3600) }
        let skies: [(sky: String, chance: Int)] = [("Thunderstorms", 60), ("Thunderstorms", 40), ("Cloudy", 0)]
        var hours: [HourlyPoint] = []
        var days = [day(start, sunrise: at(0, 7), sunset: at(0, 18))]
        for (i, s) in skies.enumerated() {
            // The day rows stay clear, so only the hours can hold the first day back.
            days.append(day(at(i + 1, 0), sunrise: at(i + 1, 7), sunset: at(i + 1, 18)))
            for h in 7..<18 {
                let base = hour(0, s.sky, chance: s.chance, feels: 10)
                hours.append(HourlyPoint(
                    time: at(i + 1, h), condition: base.condition, tempC: base.tempC, apparentTempC: base.apparentTempC,
                    precipMM: 0, windKph: 8, windGustKph: 12, windDirDeg: nil, humidity: nil, pressureHPa: nil,
                    dewPointC: nil, cloudCover: nil, uvIndex: nil, precipProb: s.chance))
            }
        }
        let base = forecast(hours)
        let plans = FlightWeek.plans(for: Forecast(
            source: "test", location: base.location, moon: nil, yesterday: nil, current: base.current, minutely: nil,
            hourly: hours, daily: days))
        XCTAssertEqual(plans.count, 3)
        XCTAssertTrue(plans[0].staysIn)
        XCTAssertNil(plans[0].best)
        XCTAssertEqual(plans[1].trouble?.label, "Least risky")
        XCTAssertNotNil(plans[1].best)
        XCTAssertNil(plans[2].trouble)
        XCTAssertNotEqual(plans.max(by: FlightWeek.isKinder)?.id, plans[0].id)
        XCTAssertEqual(plans.min(by: FlightWeek.isKinder)?.id, plans[0].id)
    }
}
