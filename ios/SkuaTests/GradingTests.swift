import XCTest

@testable import Skua

// GradingTests covers how a window of hours is graded and what gets said about it.
final class GradingTests: XCTestCase {
    // top is the start of an hour a little ahead of now, so no window is under way.
    private let top = Date(timeIntervalSince1970: ((Date().timeIntervalSince1970 / 3600).rounded(.up) + 4) * 3600)

    // hour builds one forecast hour, offset hours after top.
    private func hour(
        _ offset: Int = 0, _ condition: String = "Cloudy", mm: Double = 0, chance: Int = 0, feels: Double = 18,
        temp: Double = 18, gust: Double? = nil
    ) -> HourlyPoint {
        HourlyPoint(
            time: top.addingTimeInterval(Double(offset) * 3600), condition: condition, tempC: temp,
            apparentTempC: feels, precipMM: mm, windKph: 8, windGustKph: gust, windDirDeg: nil, humidity: nil,
            pressureHPa: nil, dewPointC: nil, cloudCover: nil, uvIndex: nil, precipProb: chance)
    }

    // forecast wraps hours in a forecast whose one day has the given rain.
    private func forecast(
        _ hours: [HourlyPoint], dayMM: Double? = nil, dayChance: Int = 0, day: String = "Rain", low: Double = 12
    ) -> Forecast {
        let now = Date()
        return Forecast(
            source: "test", location: Location(lat: 36.6, lon: -121.9), moon: nil, yesterday: nil,
            current: Current(
                time: now, condition: "Cloudy", tempC: 18, apparentTempC: 18, precipMM: 0, windKph: 8, humidity: 70,
                windDirDeg: 180, uvIndex: 1, pressureHPa: 1012, dewPointC: 10, visibilityKm: 10, windGustKph: 12,
                cloudCover: 60, isDay: true),
            minutely: nil, hourly: hours,
            daily: [
                DailyPoint(
                    date: now, sunrise: now.addingTimeInterval(-3600), sunset: now.addingTimeInterval(14 * 3600),
                    condition: day, highC: 20, lowC: low, apparentHighC: nil, apparentLowC: nil, uvIndexMax: 3,
                    precipSumMM: dayMM, windMaxKph: nil, windGustMaxKph: nil, daylightSec: nil, precipProb: dayChance)
            ])
    }

    // grade reads the grade and hazard of a set of hours as "Fair downpour".
    private func grade(_ hours: HourlyPoint...) -> String {
        guard let s = windowStats(hours) else { return "none" }
        let g = gradeFromStats(s)
        return "\(g.grade) \(g.hazard)"
    }

    // event grades a calendar event over the first hours from top and returns its verdict.
    private func event(_ hours: [HourlyPoint], from: Int = 0, long: Int = 1) -> PlanVerdict? {
        let start = top.addingTimeInterval(Double(from) * 3600)
        let fc = forecast(hours)
        guard let v = gradeWindow(fc, start: start, end: start.addingTimeInterval(Double(long) * 3600), kind: .event)
        else { return nil }
        return PlanVerdict(
            grade: v.grade, hazard: v.hazard, color: v.color,
            line: eventLine(fc, start: start, end: start.addingTimeInterval(Double(long) * 3600), base: v),
            lo: v.lo, hi: v.hi, falls: v.falls, chance: v.chance, gustMax: v.gustMax, uvMax: v.uvMax)
    }

    // testDownpours checks heavy rain grades by name or amount, never below a 30% chance.
    func testDownpours() {
        XCTAssertEqual(grade(hour(0, "Heavy Rain", mm: 6.3, chance: 46)), "Fair downpour")
        XCTAssertEqual(grade(hour(0, "Heavy rain", chance: 40)), "Fair downpour")
        XCTAssertEqual(grade(hour(0, "Rain", mm: 2.5, chance: 30)), "Fair downpour")
        XCTAssertEqual(grade(hour(0, "Rain", mm: 2.5, chance: 29)), "Good clear")
        XCTAssertEqual(grade(hour(0, "Rain", mm: 2.4, chance: 40)), "Good showers")
        XCTAssertEqual(grade(hour(0, "Heavy Rain", mm: 6, chance: 60)), "Rough downpour")
        XCTAssertEqual(grade(hour(0, "Rain", mm: 0.2, chance: 45), hour(1, "Rain", mm: 6, chance: 10)), "Good showers")
    }

    // testStorms checks every storm the two weather sources name, at each threshold.
    func testStorms() {
        for name in [
            "Thunderstorms", "Isolated Thunderstorms", "Scattered Thunderstorms", "Strong Storms", "Tropical Storm",
            "Hurricane", "Thunderstorm", "Thunderstorm with hail",
        ] {
            XCTAssertEqual(grade(hour(0, name, mm: 5, chance: 20)), "Good clear", name)
            XCTAssertEqual(grade(hour(0, name, mm: 5, chance: 30)), "Fair storm", name)
            XCTAssertEqual(grade(hour(0, name, mm: 5, chance: 50)), "Rough storm", name)
        }
    }

    // testSnow checks snow grades by name, amount, and chance.
    func testSnow() {
        for name in ["Snow", "Blowing Snow", "Light snow", "Snow grains", "Snow showers"] {
            XCTAssertEqual(grade(hour(0, name, mm: 0.4, chance: 70)), "Fair snow", name)
            XCTAssertEqual(grade(hour(0, name, mm: 0.3, chance: 40)), "Good flurries", name)
            XCTAssertEqual(grade(hour(0, name, mm: 0.3, chance: 29)), "Good clear", name)
            XCTAssertEqual(grade(hour(0, name, mm: 2.5, chance: 60)), "Rough heavySnow", name)
            XCTAssertEqual(grade(hour(0, name, mm: 0.9, chance: 60)), "Fair snow", name)
        }
        for name in ["Heavy Snow", "Blizzard", "Heavy snow showers"] {
            XCTAssertEqual(grade(hour(0, name, chance: 40)), "Fair heavySnow", name)
            XCTAssertEqual(grade(hour(0, name, chance: 50)), "Rough heavySnow", name)
        }
        for name in ["Flurries", "Sun Flurries"] {
            XCTAssertEqual(grade(hour(0, name, mm: 0.2, chance: 80)), "Good flurries", name)
            XCTAssertEqual(grade(hour(0, name, mm: 1, chance: 30)), "Fair heavySnow", name)
        }
    }

    // testIceAndSleet checks freezing rain is ice at any amount and hail alone is sleet.
    func testIceAndSleet() {
        for name in ["Freezing Rain", "Freezing Drizzle", "Freezing rain", "Freezing drizzle"] {
            XCTAssertEqual(grade(hour(0, name, mm: 0.1, chance: 30)), "Fair ice", name)
            XCTAssertEqual(grade(hour(0, name, mm: 0.1, chance: 50)), "Rough ice", name)
            XCTAssertEqual(grade(hour(0, name, mm: 6, chance: 30)), "Fair ice", name)
        }
        for name in ["Sleet", "Wintry Mix", "Hail"] {
            XCTAssertEqual(grade(hour(0, name, mm: 3, chance: 59)), "Fair sleet", name)
            XCTAssertEqual(grade(hour(0, name, mm: 3, chance: 60)), "Rough sleet", name)
        }
    }

    // testMixedWindows checks each kind keeps its own chance and the worst one speaks.
    func testMixedWindows() throws {
        XCTAssertEqual(grade(hour(0, "Rain", chance: 40), hour(1, "Snow", mm: 0.4, chance: 70)), "Fair snow")
        XCTAssertEqual(grade(hour(0, "Rain", chance: 65), hour(1, "Freezing Rain", chance: 50)), "Rough ice")
        let bitter = try XCTUnwrap(event([hour(0, "Light snow", mm: 0.2, chance: 60, feels: -10, temp: -10)]))
        XCTAssertEqual(bitter.grade + " " + bitter.hazard, "Rough cold")
        XCTAssertTrue(bitter.line.contains("Hard cold"), bitter.line)
        let mild = try XCTUnwrap(event([hour(0, "Light snow", mm: 0.2, chance: 60, feels: -2, temp: -2)]))
        XCTAssertEqual(mild.grade + " " + mild.hazard, "Fair snow")
        XCTAssertTrue(mild.line.hasPrefix("Snow's likely"), mild.line)
    }

    // testDailySnow checks a day past the hourly forecast grades on its condition and chance.
    func testDailySnow() throws {
        let daily = { (name: String, chance: Int) in
            let fc = self.forecast([], dayMM: 20, dayChance: chance, day: name, low: 2)
            let v = try XCTUnwrap(gradeWindow(fc, start: Date(), end: Date().addingTimeInterval(3600), kind: .hike))
            return v.grade + " " + v.hazard
        }
        XCTAssertEqual(try daily("Heavy Snow", 80), "Fair snow")
        XCTAssertEqual(try daily("Snow", 40), "Good flurries")
        XCTAssertEqual(try daily("Freezing Rain", 50), "Rough ice")
        XCTAssertEqual(try daily("Heavy Rain", 60), "Rough rain")
        XCTAssertEqual(try daily("Thunderstorms", 40), "Fair storm")
    }

    // testNoRainWordsInSnow checks every line, reason, and tile for frozen weather.
    func testNoRainWordsInSnow() {
        let allowed = "Rain could freeze where it lands. Check the road before you go, and walk like me, slow and flat-footed."
        for hazard in ["ice", "heavySnow", "sleet", "snow", "flurries"] {
            for rough in [false, true] {
                let line = frozenLine(hazard: hazard, rough: rough) ?? "rain"
                if line != allowed { XCTAssertFalse(line.lowercased().contains("rain"), line) }
                for kind in PlanKind.allCases {
                    let plan = planLine(kind: kind, hazard: hazard, rough: rough)
                    XCTAssertFalse(plan.lowercased().contains("rain"), plan)
                    XCTAssertEqual(plan, planLine(kind: .run, hazard: hazard, rough: rough))
                }
                let v = PlanVerdict(
                    grade: rough ? "Rough" : "Fair", hazard: hazard, color: .clear, line: "", lo: 0, hi: 0, falls: "snow",
                    chance: 0, gustMax: 0, uvMax: 0)
                XCTAssertFalse((hazardHint(v) ?? "rain").contains("rain"), hazard)
            }
        }
        let base = windowStats([hour(0, "Snow", mm: 0.4, chance: 80)])!, dry = windowStats([hour()])!
        XCTAssertFalse(shiftReason(delta: 1, base: base, shifted: dry).contains("rain"))
    }

    // testChanceMatchesHerLine checks the chance beside a verdict names what she talks about.
    func testChanceMatchesHerLine() throws {
        let shown = { (hours: [HourlyPoint]) in
            let v = try XCTUnwrap(self.event(hours, long: hours.count))
            return "\(v.hazard): \(v.chance)% \(v.falls)"
        }
        XCTAssertEqual(try shown([hour(0, "Rain", chance: 65), hour(1, "Freezing Rain", mm: 0.1, chance: 50)]), "ice: 50% ice")
        XCTAssertEqual(try shown([hour(0, "Snow", mm: 0.3, chance: 40, gust: 70)]), "wind: 40% snow")
        XCTAssertEqual(try shown([hour(0, "Thunderstorms", chance: 40)]), "storm: 40% thunder")
        XCTAssertEqual(try shown([hour(0, "Thunderstorms", chance: 40, gust: 70)]), "wind: 40% thunder")
        XCTAssertEqual(try shown([hour(0, "Heavy Rain", chance: 46), hour(1, "Rain", chance: 48)]), "downpour: 46% rain")
        XCTAssertEqual(try shown([hour(0, "Flurries", chance: 45)]), "flurries: 45% snow")
        XCTAssertEqual(try shown([hour(0, "Snow", chance: 25)]), "clear: 25% snow")
        XCTAssertEqual(try shown([hour(0, "Sleet", chance: 60)]), "sleet: 60% sleet")
    }

    // testDayLines checks a day's words fit a whole day and storms only promise a dry morning.
    func testDayLines() throws {
        for hazard in ["storm", "downpour", "ice", "heavySnow", "sleet", "snow", "flurries", "fog"] {
            for rough in [false, true] {
                let line = try XCTUnwrap(FlightWeek.dayLine(hazard: hazard, rough: rough, hours: []))
                XCTAssertFalse(line.contains("this one") || line.contains("right on it"), line)
            }
        }
        for hazard in ["rain", "showers", "heat", "wind", "cold", "clear"] {
            XCTAssertNil(FlightWeek.dayLine(hazard: hazard, rough: true, hours: []))
        }
        var cal = Calendar.current
        cal.timeZone = PlaceClock.zone
        let storms = (0..<24).map { hour($0, "Thunderstorms", chance: 60) }
        let nine = storms.filter { cal.component(.hour, from: $0.time) == 9 }
        let three = storms.filter { cal.component(.hour, from: $0.time) == 15 }
        let loose = "A stormy one. Keep plans loose, and go in at the first rumble."
        XCTAssertEqual(FlightWeek.dayLine(hazard: "storm", rough: true, hours: nine), loose)
        XCTAssertEqual(FlightWeek.dayLine(hazard: "storm", rough: true, hours: []), loose)
        XCTAssertTrue(
            try XCTUnwrap(FlightWeek.dayLine(hazard: "storm", rough: true, hours: three)).contains("early or not at all"))
    }

    // testWeekNamesSnow checks the week strip and a day's read never call snow wet or clear.
    func testWeekNamesSnow() throws {
        let days = ["Clear", "Snow", "Freezing Rain", "Sleet", "Heavy Snow", "Thunderstorms", "Heavy Rain"].enumerated().map { i, name in
            DailyPoint(
                date: Date().addingTimeInterval(Double(i) * 86400), sunrise: .distantPast, sunset: .distantPast,
                condition: name, highC: 3, lowC: 1, apparentHighC: nil, apparentLowC: nil, uvIndexMax: 1,
                precipSumMM: nil, windMaxKph: nil, windGustMaxKph: nil, daylightSec: nil, precipProb: 60)
        }
        let plain = forecast([])
        let fc = Forecast(
            source: plain.source, location: plain.location, moon: nil, yesterday: nil, current: plain.current,
            minutely: nil, hourly: [], daily: days)
        let week = FlightWeek.plans(for: fc)
        XCTAssertEqual(Array(week.map(\.label).prefix(4)), ["Snowy", "Icy", "Sleet", "Heavy snow"])
        XCTAssertEqual(
            try XCTUnwrap(week.first.map { FlightWeek.take(for: $0) }),
            "Snow's likely. Boots, a warm coat, and a few extra minutes on the road.")
        for day in week { XCTAssertFalse(FlightWeek.take(for: day).contains("right through"), day.label) }
        XCTAssertEqual(week.suffix(3).map { FlightWeek.take(for: $0) }, [
            "A heavy snow day. Boots, the warm coat, and twice the time to get anywhere.",
            "A stormy one. Keep plans loose, and go in at the first rumble.",
            "A soaker of a day. Real cover, dry socks, and no hurry.",
        ])
    }

    // testWeekWords checks the strip's words for storms, downpours, and plain rain.
    func testWeekWords() throws {
        let label = { (name: String, mm: Double?, chance: Int, hours: [HourlyPoint]) in
            let days = [0, 1].map { i in
                DailyPoint(
                    date: hours.first?.time ?? Date().addingTimeInterval(Double(i) * 86400), sunrise: .distantPast,
                    sunset: .distantPast, condition: name, highC: 18, lowC: 12, apparentHighC: nil, apparentLowC: nil,
                    uvIndexMax: 1, precipSumMM: mm, windMaxKph: nil, windGustMaxKph: nil, daylightSec: nil,
                    precipProb: chance)
            }
            let plain = self.forecast([])
            let fc = Forecast(
                source: plain.source, location: plain.location, moon: nil, yesterday: nil, current: plain.current,
                minutely: nil, hourly: hours, daily: days)
            let day = try XCTUnwrap(FlightWeek.plans(for: fc).first)
            XCTAssertFalse(FlightWeek.take(for: day).contains("right through"), day.label)
            return "\(day.grade) \(day.hazard) \(day.label)"
        }
        XCTAssertEqual(try label("Rain", 6, 65, []), "Rough rain Rainy")
        XCTAssertEqual(try label("Rain", 6, 55, []), "Fair rain Wet")
        XCTAssertEqual(try label("Rain", 6, 40, []), "Good showers Showers")
        XCTAssertEqual(try label("Heavy Rain", 6, 65, []), "Rough downpour Washout")
        XCTAssertEqual(try label("Heavy Rain", nil, 40, []), "Fair downpour Could pour")
        XCTAssertEqual(try label("Rain", 25, 65, []), "Rough downpour Washout")
        XCTAssertEqual(try label("Thunderstorms", 6, 40, []), "Fair storm Storm risk")
        XCTAssertEqual(try label("Thunderstorms", 30, 60, []), "Rough storm Stormy")
        var cal = Calendar.current
        cal.timeZone = PlaceClock.zone
        let midnight = cal.startOfDay(for: Date().addingTimeInterval(86400))
        let start = Int(midnight.timeIntervalSince(top) / 3600)
        let light = (0..<24).map { hour(start + $0, "Rain", mm: 1.5, chance: 65) }
        XCTAssertEqual(try label("Heavy Rain", 36, 65, light), "Rough rain Rainy")
        let burst = light.dropLast() + [hour(start + 23, "Rain", mm: 3, chance: 40)]
        XCTAssertEqual(try label("Rain", 6, 65, Array(burst)), "Rough downpour Washout")
    }

    // testFarStorms checks an event past the hourly forecast hears about a stormy day.
    func testFarStorms() throws {
        let start = Date().addingTimeInterval(3600)
        let ev = CalEvent(id: "x", title: "Game", start: start, end: start.addingTimeInterval(3600), location: nil)
        let v = try XCTUnwrap(gradeEvent(forecast([], dayMM: 6, dayChance: 40, day: "Thunderstorms", low: 12), event: ev))
        XCTAssertEqual("\(v.grade) \(v.hazard) \(v.chance)% \(v.falls)", "Fair storm 40% thunder")
        XCTAssertTrue(v.line.contains("Thunder"), v.line)
    }

    // testNamesTheHazardThatEarnedTheGrade checks light rain does not take the blame for heat.
    func testNamesTheHazardThatEarnedTheGrade() throws {
        let v = try XCTUnwrap(event([hour(0, "Light Rain", mm: 0.3, chance: 52, feels: 39)]))
        XCTAssertEqual(v.grade, "Rough")
        XCTAssertEqual(v.hazard, "heat")
        XCTAssertTrue(v.line.contains("Hot the whole block"), v.line)
        XCTAssertEqual(grade(hour(0, "Rain", chance: 60, feels: 39)), "Rough rain")
    }

    // testFogChangesWordsOnly checks fog stays Good and says where in the window it falls.
    func testFogChangesWordsOnly() throws {
        let first = try XCTUnwrap(event([hour(0, "Foggy"), hour(1)], long: 2))
        XCTAssertEqual(first.grade + " " + first.hazard, "Good fog")
        XCTAssertEqual(first.line, "Foggy getting there. Leave a little early and take the road slow.")
        let later = try XCTUnwrap(event([hour(0), hour(1, "Rime fog")], long: 2))
        XCTAssertEqual(later.grade + " " + later.hazard, "Good fog")
        XCTAssertEqual(
            later.line,
            "Fog settles in around \(top.addingTimeInterval(3600).placeHour). Take the road slow on the way home.")
        XCTAssertEqual(grade(hour(0, "Foggy", chance: 40)), "Good showers")
        XCTAssertEqual(grade(hour(0, "Haze")), "Good clear")
    }

    // testFogUnderWay checks an event already going hears about the drive home.
    func testFogUnderWay() throws {
        let fc = forecast([hour(0, "Foggy"), hour(1, "Foggy")])
        let end = top.addingTimeInterval(7200)
        let v = try XCTUnwrap(gradeWindow(fc, start: top, end: end, kind: .event))
        XCTAssertEqual(
            eventLine(fc, start: top, end: end, base: v, now: top.addingTimeInterval(1800)),
            "Foggy out there now. Take the road slow on the way home.")
    }

    // testDailyFallbackReadsChanceOnly checks a wet day's total never grades one hour of it.
    func testDailyFallbackReadsChanceOnly() throws {
        let fc = forecast([], dayMM: 20, dayChance: 40)
        let v = try XCTUnwrap(gradeWindow(fc, start: Date(), end: Date().addingTimeInterval(3600), kind: .run))
        XCTAssertEqual(v.grade + " " + v.hazard, "Good showers")
    }

    // testNeverShiftsIntoAWorseGrade checks a drier-looking storm is not offered.
    func testNeverShiftsIntoAWorseGrade() {
        let plan = Plan(id: UUID(), title: "Run", kind: .run, start: top, hours: 1, place: nil)
        let trap = forecast([
            hour(-2, "Thunderstorms", chance: 32), hour(-1, "Heavy Rain", mm: 6, chance: 31),
            hour(0, "Drizzle", mm: 0.2, chance: 49, feels: 35), hour(1, "Thunderstorms", chance: 32),
            hour(2, "Freezing Rain", mm: 0.1, chance: 31),
        ])
        XCTAssertNil(bestShift(trap, plan: plan))
        let way = forecast([
            hour(-2, "Thunderstorms", chance: 32), hour(-1, "Heavy Rain", mm: 6, chance: 31),
            hour(0, "Drizzle", mm: 0.2, chance: 49), hour(1, "Cloudy", chance: 5), hour(2, "Cloudy", chance: 20),
        ])
        XCTAssertEqual(bestShift(way, plan: plan)?.deltaHours, 1)
        XCTAssertEqual(bestShift(way, plan: plan)?.grade, "Good")
    }

    // testScoresTroubleOnce checks the larger penalty applies alone.
    func testScoresTroubleOnce() throws {
        let score = { (hours: [HourlyPoint]) in statsScore(try XCTUnwrap(windowStats(hours))) }
        let plain = try score([hour(0, "Rain", mm: 1, chance: 40)])
        XCTAssertEqual(try score([hour(0, "Heavy Rain", mm: 6, chance: 40)]), plain - 25)
        XCTAssertEqual(try score([hour(0, "Thunderstorms", chance: 40), hour(1, "Heavy Rain", chance: 40)]), plain - 40)
        XCTAssertEqual(try score([hour(0, "Freezing Rain", chance: 40), hour(1, "Snow", chance: 40)]), plain - 40)
        XCTAssertEqual(try score([hour(0, "Sleet", chance: 40), hour(1, "Snow", chance: 40)]), plain - 25)
        XCTAssertEqual(try score([hour(0, "Snow", chance: 40)]), plain - 10)
    }

    // testBestHourEndsBySunset checks the pick is over by sunset when a Good hour is,
    // for today and for a day of the week, and stays put when none is left.
    func testBestHourEndsBySunset() throws {
        let sunset = top.addingTimeInterval(1.5 * 3600)
        let day = { (hours: [HourlyPoint]) -> Forecast in
            let fc = self.forecast(hours)
            let d = fc.daily[0]
            return Forecast(
                source: fc.source, location: fc.location, moon: nil, yesterday: nil, current: fc.current, minutely: nil,
                hourly: hours,
                daily: [
                    DailyPoint(
                        date: d.date, sunrise: d.sunrise, sunset: sunset, condition: "Clear", highC: 20, lowC: 12,
                        apparentHighC: nil, apparentLowC: nil, uvIndexMax: 3, precipSumMM: nil, windMaxKph: nil,
                        windGustMaxKph: nil, daylightSec: nil, precipProb: 0)
                ])
        }
        let both = day([hour(0, "Clear", feels: 25), hour(1, "Clear", feels: 21)])
        XCTAssertEqual(FlightPlan.bestHour(for: both)?.at, top)
        let last = day([hour(1, "Clear", feels: 21)])
        XCTAssertEqual(FlightPlan.bestHour(for: last)?.at, top.addingTimeInterval(3600))
        let rough = day([hour(0, "Rain", mm: 1, chance: 70), hour(1, "Clear", feels: 21)])
        XCTAssertEqual(FlightPlan.bestHour(for: rough)?.at, top.addingTimeInterval(3600))
    }

    // testIsGoodMatchesTheGrade checks an hour's own Good is the grade's Good.
    func testIsGoodMatchesTheGrade() throws {
        let skies = [
            ("Cloudy", 0.0), ("Rain", 1), ("Heavy Rain", 6), ("Thunderstorms", 1), ("Sleet", 1), ("Freezing Rain", 1),
            ("Snow", 0.2), ("Heavy Snow", 3), ("Flurries", 0.1),
        ]
        for (sky, mm) in skies {
            for chance in stride(from: 0, through: 100, by: 5) {
                for (temp, feels, gust) in [(18.0, 18.0, 10.0), (0, -2, 10), (1, 0, 10), (34, 36, 10), (18, 18, 50)] {
                    let h = hour(0, sky, mm: mm, chance: chance, feels: feels, temp: temp, gust: gust)
                    let grade = gradeFromStats(try XCTUnwrap(windowStats([h]))).grade
                    XCTAssertEqual(h.isGood, grade == "Good", "\(sky) \(chance)% \(temp) \(feels) \(gust) is \(grade)")
                }
            }
        }
    }

    // testBestHourAvoidsDownpours checks a pleasant storm loses to a plainer dry hour.
    func testBestHourAvoidsDownpours() {
        let free = forecast([hour(0, "Thunderstorms", chance: 30, feels: 21), hour(1, "Cloudy", chance: 25, feels: 8)])
        XCTAssertEqual(FlightPlan.bestHour(for: free)?.at, top.addingTimeInterval(3600))
        let icy = forecast([hour(0, "Sleet", chance: 30, feels: 21), hour(1, "Snow", chance: 45, feels: 1)])
        XCTAssertEqual(FlightPlan.bestHour(for: icy)?.at, top.addingTimeInterval(3600))
        let none = forecast([hour(0, "Thunderstorms", chance: 30, feels: 21), hour(1, "Heavy Rain", chance: 60, feels: 8)])
        XCTAssertEqual(FlightPlan.bestHour(for: none)?.at, top)
    }

    // testHints checks the tiles name a storm and a downpour.
    func testHints() throws {
        let hint = { (h: HourlyPoint) in hazardHint(try XCTUnwrap(self.event([h]))) }
        XCTAssertEqual(try hint(hour(0, "Thunderstorms", chance: 30)), "thunder possible")
        XCTAssertEqual(try hint(hour(0, "Thunderstorms", chance: 50)), "thunderstorms")
        XCTAssertEqual(try hint(hour(0, "Heavy Rain", chance: 46)), "could pour")
        XCTAssertEqual(try hint(hour(0, "Heavy Rain", chance: 60)), "heavy rain")
        XCTAssertNil(try hint(hour(0, "Rain", chance: 60)))
    }

    // testHomePageLinesStayPut checks the three lines the home page quotes.
    func testHomePageLinesStayPut() throws {
        XCTAssertEqual(
            try XCTUnwrap(event([hour(0, "Clear")])).line, "Sky's on your side for this one. Go do your thing.")
        XCTAssertEqual(
            try XCTUnwrap(event([hour(0, "Partly Cloudy", chance: 30)])).line,
            "A shower could wander by. Tuck a jacket in your bag and carry on.")
        XCTAssertEqual(
            try XCTUnwrap(event([hour(0, "Rain", mm: 1, chance: 60)])).line,
            "Rain sits right on it. You're likely locked in, so pack real cover and mind the footing.")
    }
}
