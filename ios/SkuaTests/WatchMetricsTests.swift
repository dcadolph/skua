import XCTest

@testable import Skua

// WatchFixture builds forecasts for the watch logic tests: a current
// observation at now, hourly points from now, and one day around them.
enum WatchFixture {
    // now is the tests' fixed moment, 2027-01-15 08:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    // current is an observation at now.
    static func current(tempC: Double = 10, condition: String = "Partly Cloudy", uv: Double = 3) -> Current {
        Current(
            time: now, condition: condition, tempC: tempC, apparentTempC: tempC - 2, precipMM: 0,
            windKph: 20, humidity: 65, windDirDeg: 315, uvIndex: uv, pressureHPa: 1015,
            dewPointC: 4, visibilityKm: 16, windGustKph: 35, cloudCover: 40, isDay: true)
    }

    // hour is one forecast hour, offset hours from now.
    static func hour(_ offset: Int, tempC: Double = 10, uv: Double? = 3, prob: Int = 10,
                     pressure: Double? = 1015) -> HourlyPoint {
        HourlyPoint(
            time: now.addingTimeInterval(Double(offset) * 3600), condition: "Cloudy", tempC: tempC,
            apparentTempC: tempC - 2, precipMM: 0, windKph: 20, windGustKph: 35, windDirDeg: 315, humidity: 65,
            pressureHPa: pressure, dewPointC: 4, cloudCover: 40, uvIndex: uv, precipProb: prob)
    }

    // day is a day with sunrise and sunset offset hours from now.
    static func day(sunrise: Double = -1, sunset: Double = 9, high: Double = 14, low: Double = 4,
                    dayOffset: Double = 0) -> DailyPoint {
        let base = now.addingTimeInterval(dayOffset * 86_400)
        return DailyPoint(
            date: base, sunrise: base.addingTimeInterval(sunrise * 3600), sunset: base.addingTimeInterval(sunset * 3600),
            condition: "Cloudy", highC: high, lowC: low, apparentHighC: nil, apparentLowC: nil, uvIndexMax: 5,
            precipSumMM: nil, windMaxKph: nil, windGustMaxKph: nil, daylightSec: nil, precipProb: 10)
    }

    // forecast assembles a forecast.
    static func forecast(current: Current = current(), hourly: [HourlyPoint] = (0..<24).map { hour($0) },
                         daily: [DailyPoint] = [day(), day(sunrise: 23, sunset: 33, dayOffset: 1)],
                         minutes: [MinutePoint]? = nil, moon: MoonInfo? = nil) -> Forecast {
        Forecast(
            source: "test", location: Location(lat: 55.86, lon: -4.25), moon: moon, yesterday: nil,
            current: current, minutely: nil, hourly: hourly, daily: daily, minutes: minutes)
    }
}

// WatchMetricsTests checks the metric readings and their formatting.
final class WatchMetricsTests: XCTestCase {
    private let now = WatchFixture.now

    override func setUp() {
        PlaceClock.zone = TimeZone(identifier: "UTC")!
    }

    // testTemperatureBothUnits checks the temperature, its gauge, and units.
    func testTemperatureBothUnits() {
        let fc = WatchFixture.forecast()
        let f = MetricReader.read(.temperature, fc, at: now, imperial: true)
        XCTAssertEqual(f?.value, "50°")
        XCTAssertEqual(f?.detail, "H 57°  L 39°")
        XCTAssertEqual(f?.gauge?.low, "39")
        XCTAssertEqual(f?.gauge?.high, "57")
        XCTAssertEqual(f?.gauge?.fraction ?? -1, 0.6, accuracy: 0.001)
        let c = MetricReader.read(.temperature, fc, at: now, imperial: false)
        XCTAssertEqual(c?.value, "10°")
        XCTAssertEqual(c?.inline, "10° Partly Cloudy")
    }

    // testWindAndPressureUnits checks speeds, directions, and pressure.
    func testWindAndPressureUnits() {
        let fc = WatchFixture.forecast()
        let w = MetricReader.read(.wind, fc, at: now, imperial: true)
        XCTAssertEqual(w?.value, "12 mph")
        XCTAssertEqual(w?.short, "12")
        XCTAssertEqual(w?.unit, "mph")
        XCTAssertEqual(w?.detail, "From NW, gusts 22")
        XCTAssertEqual(w?.windFrom, 315)
        XCTAssertEqual(MetricReader.read(.wind, fc, at: now, imperial: false)?.value, "20 km/h")
        XCTAssertEqual(MetricReader.read(.pressure, fc, at: now, imperial: false)?.value, "1015 hPa")
        XCTAssertEqual(MetricReader.read(.pressure, fc, at: now, imperial: true)?.value, "29.97 inHg")
        XCTAssertEqual(MetricReader.read(.visibility, fc, at: now, imperial: true)?.value, "9.9 mi")
        XCTAssertEqual(MetricReader.read(.visibility, fc, at: now, imperial: false)?.value, "16 km")
    }

    // testPressureTrend checks the three-hour trend words.
    func testPressureTrend() {
        let falling = WatchFixture.forecast(hourly: (0..<6).map { WatchFixture.hour($0, pressure: 1015 - Double($0)) })
        XCTAssertEqual(MetricReader.pressureTrend(falling, at: now), "Falling")
        let steady = WatchFixture.forecast(hourly: (0..<6).map { WatchFixture.hour($0) })
        XCTAssertEqual(MetricReader.pressureTrend(steady, at: now), "Steady")
        let missing = WatchFixture.forecast(hourly: (0..<6).map { WatchFixture.hour($0, pressure: nil) })
        XCTAssertNil(MetricReader.pressureTrend(missing, at: now))
    }

    // testMissingDataReadsNil checks a metric the forecast lacks is nil, not
    // made up.
    func testMissingDataReadsNil() {
        let noHours = WatchFixture.forecast(hourly: [])
        XCTAssertNil(MetricReader.read(.rainChance, noHours, at: now))
        XCTAssertNil(MetricReader.read(.moon, noHours, at: now))
        XCTAssertNil(MetricReader.read(.rainNextHour, noHours, at: now))
        XCTAssertNil(MetricReader.read(.highLow, WatchFixture.forecast(daily: []), at: now))
        XCTAssertNil(MetricReader.series(.visibility, noHours, from: now))
    }

    // testUVPeakAndWords checks the UV detail names the coming peak.
    func testUVPeakAndWords() {
        let hours = (0..<10).map { WatchFixture.hour($0, uv: [3, 5, 7, 6, 4, 2, 0, 0, 0, 0][$0]) }
        let uv = MetricReader.read(.uv, WatchFixture.forecast(hourly: hours), at: now)
        XCTAssertEqual(uv?.value, "3")
        XCTAssertEqual(uv?.detail, "Moderate, peak 7 at \(now.addingTimeInterval(2 * 3600).placeHour)")
        XCTAssertEqual(uv?.gauge?.fraction ?? -1, 3.0 / 11, accuracy: 0.001)
    }

    // testRainChanceAndSun checks the chance, its peak, and the sun events.
    func testRainChanceAndSun() {
        let hours = (0..<12).map { WatchFixture.hour($0, prob: $0 == 5 ? 70 : 20) }
        let fc = WatchFixture.forecast(hourly: hours)
        let chance = MetricReader.read(.rainChance, fc, at: now)
        XCTAssertEqual(chance?.value, "20%")
        XCTAssertEqual(chance?.detail, "Peak 70% at \(now.addingTimeInterval(5 * 3600).placeHour)")
        let sun = MetricReader.read(.sun, fc, at: now)
        XCTAssertEqual(sun?.label, "Sunset")
        XCTAssertEqual(sun?.value, now.addingTimeInterval(9 * 3600).placeTime)
        XCTAssertEqual(sun?.detail, "Daylight 10h 0m")
        XCTAssertEqual(sun?.gauge?.fraction ?? -1, 0.1, accuracy: 0.001)
        let night = MetricReader.read(.sun, fc, at: now.addingTimeInterval(10 * 3600))
        XCTAssertEqual(night?.label, "Sunrise")
        XCTAssertNil(night?.gauge)
    }

    // testMoonAndBonxie checks the moon's words and Bonxie's dress.
    func testMoonAndBonxie() {
        let moon = MoonInfo(phase: 0.3, illumination: 0.87, name: "Waxing gibbous", index: 3)
        let fc = WatchFixture.forecast(moon: moon)
        let m = MetricReader.read(.moon, fc, at: now)
        XCTAssertEqual(m?.inline, "Waxing gibbous, 87% lit")
        XCTAssertEqual(m?.symbol, "moonphase.waxing.gibbous.inverse")
        let b = MetricReader.read(.bonxie, fc, at: now, imperial: false)
        XCTAssertEqual(b?.art, "BonxieClearTile")
        XCTAssertEqual(b?.value, "Out for the day")
        let wet = WatchFixture.forecast(current: WatchFixture.current(condition: "Rain"))
        XCTAssertEqual(MetricReader.read(.bonxie, wet, at: now)?.art, "BonxieRainTile")
    }

    // testRainNextHourShort checks the countdown's short forms.
    func testRainNextHourShort() {
        let mins = (0..<61).map { i -> MinutePoint in
            let wet = i >= 12 && i < 30
            return MinutePoint(time: now.addingTimeInterval(Double(i) * 60), mmPerHour: wet ? 1.5 : 0,
                               chance: wet ? 1 : 0, kind: "rain")
        }
        let r = MetricReader.read(.rainNextHour, WatchFixture.forecast(minutes: mins), at: now)
        XCTAssertEqual(r?.short, "12m")
        XCTAssertEqual(r?.value, "Rain in 12 min")
        XCTAssertEqual(r?.gauge?.fraction ?? -1, 48.0 / 60, accuracy: 0.001)
        let dry = (0..<61).map { MinutePoint(time: now.addingTimeInterval(Double($0) * 60), mmPerHour: 0, chance: 0, kind: "none") }
        XCTAssertEqual(MetricReader.read(.rainNextHour, WatchFixture.forecast(minutes: dry), at: now)?.short, "Dry")
    }

    // testSeriesUnitsAndLength checks a chart's values are in display units.
    func testSeriesUnitsAndLength() {
        let fc = WatchFixture.forecast()
        let s = MetricReader.series(.temperature, fc, from: now, imperial: true)
        XCTAssertEqual(s?.count, 12)
        XCTAssertEqual(s?.first?.value ?? 0, 50, accuracy: 0.001)
        XCTAssertNil(MetricReader.series(.moon, fc, from: now))
    }

    // testCompassAndUnits checks the small formatters.
    func testCompassAndUnits() {
        XCTAssertEqual(compass(0), "N")
        XCTAssertEqual(compass(359), "N")
        XCTAssertEqual(compass(-90), "W")
        XCTAssertEqual(compass(225), "SW")
        XCTAssertEqual(Units(imperial: false).distanceNumber(4.26), "4.3")
        XCTAssertEqual(MetricReader.durationLabel(8 * 3600 + 42 * 60), "8h 42m")
    }
}
