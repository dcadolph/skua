import XCTest

@testable import Skua

final class RainCallTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // forecast builds a fixture with the given condition and rate, observed at
    // a moment, and a minute nowcast.
    private func forecast(_ condition: String, precipMM: Double, minutes: [MinutePoint],
                          at time: Date? = nil) -> Forecast {
        let current = Current(
            time: time ?? now, condition: condition, tempC: 22, apparentTempC: 22, precipMM: precipMM,
            windKph: 8, humidity: 80, windDirDeg: 180, uvIndex: 1, pressureHPa: 1012,
            dewPointC: 18, visibilityKm: 10, windGustKph: 12, cloudCover: 90, isDay: true)
        return Forecast(
            source: "test", location: Location(lat: 30.27, lon: -97.74), moon: nil, yesterday: nil,
            current: current, minutely: nil, hourly: [], daily: [], minutes: minutes)
    }

    // series builds count minutes starting at now, wet and likely at the given
    // offsets in minutes and dry elsewhere.
    private func series(count: Int, wetAt: [Int] = []) -> [MinutePoint] {
        (0..<count).map { i in
            let wet = wetAt.contains(i)
            return MinutePoint(
                time: now.addingTimeInterval(Double(i) * 60), mmPerHour: wet ? 2 : 0,
                chance: wet ? 1 : 0, kind: wet ? "rain" : "none")
        }
    }

    // testRainingNowWithDryMinutely covers the 2026-10-14 case.
    func testRainingNowWithDryMinutely() {
        let got = RainCall.make(forecast("Rain", precipMM: 2.0, minutes: series(count: 60)), now: now)
        XCTAssertEqual(got, "Rain now")
    }

    // testHeavyRateWithClearCondition checks the rate alone triggers the call.
    func testHeavyRateWithClearCondition() {
        let got = RainCall.make(forecast("Clear", precipMM: 1.0, minutes: series(count: 60)), now: now)
        XCTAssertEqual(got, "Rain now")
    }

    // testTraceRateWithCloudyCondition checks a trace under a dry sky is not rain,
    // the 2026-12-05 case.
    func testTraceRateWithCloudyCondition() {
        let got = RainCall.make(forecast("Cloudy", precipMM: 0.3, minutes: series(count: 60)), now: now)
        XCTAssertEqual(got, "Dry next 60m")
    }

    // testRainAheadInThirtyMinutes calls likely rain later in the hour.
    func testRainAheadInThirtyMinutes() {
        let got = RainCall.make(forecast("Clear", precipMM: 0, minutes: series(count: 60, wetAt: [30])), now: now)
        XCTAssertEqual(got, "Rain ~30m")
    }

    // testModelOnlyIsNoCall checks a forecast with only the 15-minute model
    // series gives no call, since that series carries no chance.
    func testModelOnlyIsNoCall() {
        let fc = Forecast(
            source: "test", location: Location(lat: 30.27, lon: -97.74), moon: nil, yesterday: nil,
            current: forecast("Clear", precipMM: 0, minutes: []).current,
            minutely: [MinutelyPoint(time: now.addingTimeInterval(1800), precipMM: 0.5)], hourly: [], daily: [])
        XCTAssertNil(RainCall.make(fc, now: now))
    }

    // testRainWithinOneMinuteIsNow checks a wet first span reads as rain now.
    func testRainWithinOneMinuteIsNow() {
        let got = RainCall.make(forecast("Clear", precipMM: 0, minutes: series(count: 60, wetAt: [0])), now: now)
        XCTAssertEqual(got, "Rain now")
    }

    // testDryForAnHour checks the dry span from sixty minutes of data.
    func testDryForAnHour() {
        let got = RainCall.make(forecast("Clear", precipMM: 0, minutes: series(count: 60)), now: now)
        XCTAssertEqual(got, "Dry next 60m")
    }

    // testTraceIsDry checks a likely minute under the half-millimeter-an-hour
    // cutoff does not count as rain.
    func testTraceIsDry() {
        var pts = series(count: 60)
        pts[30] = MinutePoint(time: now.addingTimeInterval(1800), mmPerHour: 0.3, chance: 1, kind: "rain")
        XCTAssertEqual(RainCall.make(forecast("Clear", precipMM: 0, minutes: pts), now: now), "Dry next 60m")
    }

    // testUnlikelyFirstMinuteIsNotNow checks a heavy first minute at a low
    // chance does not read as rain now.
    func testUnlikelyFirstMinuteIsNotNow() {
        var pts = series(count: 60)
        pts[0] = MinutePoint(time: now, mmPerHour: 4, chance: 0.1, kind: "rain")
        XCTAssertEqual(RainCall.make(forecast("Clear", precipMM: 0, minutes: pts), now: now), "Dry next 60m")
    }

    // testEmptyNowcast checks that no series gives no call.
    func testEmptyNowcast() {
        XCTAssertNil(RainCall.make(forecast("Clear", precipMM: 0, minutes: []), now: now))
    }

    // testRainInSpanUnderway counts rain in a span that began just before now.
    func testRainInSpanUnderway() {
        let now = Date(timeIntervalSince1970: 1_792_000_040)
        let pts = [MinutePoint(time: now.addingTimeInterval(-40), mmPerHour: 0.8, chance: 1, kind: "rain")]
        XCTAssertEqual(RainCall.make(forecast("Cloudy", precipMM: 0, minutes: pts, at: now), now: now), "Rain now")
    }
}
