import XCTest

@testable import Skua

// AirReadTests checks the air quality reading the watch shows: when a read
// holds, how it reads as a metric and on a gauge, the Smart Stack moment, and
// the sync rules that carry the read to the watch.
final class AirReadTests: XCTestCase {
    private let now = WatchFixture.now

    override func setUp() {
        PlaceClock.zone = TimeZone(identifier: "America/Chicago")!
    }

    // air builds an air quality read taken at a moment.
    private func air(_ aqi: Int, at time: Date, category: String = "Moderate") -> AirQuality {
        AirQuality(time: time, category: category, usAqi: aqi, pm25: 21, pm10: 21.8, ozone: 3, no2: 39.3, uvIndex: 0)
    }

    // forecast is the shared fixture carrying the given read.
    private func forecast(air a: AirQuality? = nil) -> Forecast {
        AirReads.attach(WatchFixture.forecast(), air: a)
    }

    // testAirHoldsSixHours keeps a read for six hours either side and drops it
    // after.
    func testAirHoldsSixHours() {
        let fc = forecast(air: air(69, at: now.addingTimeInterval(-3600)))
        XCTAssertEqual(AirReads.air(fc, at: now)?.usAqi, 69)
        XCTAssertNotNil(AirReads.air(fc, at: now.addingTimeInterval(5 * 3600 - 1)))
        XCTAssertNil(AirReads.air(fc, at: now.addingTimeInterval(5 * 3600)))
        XCTAssertNil(AirReads.air(forecast(), at: now))
    }

    // testMetricReadings reads air quality as a metric, with the category in
    // the detail, and nil when the read is missing.
    func testMetricReadings() {
        let fc = forecast(air: air(69, at: now))
        let a = MetricReader.read(.airQuality, fc, at: now)
        XCTAssertEqual(a?.short, "69")
        XCTAssertEqual(a?.value, "69 AQI")
        XCTAssertEqual(a?.detail, "Moderate")
        XCTAssertNil(MetricReader.read(.airQuality, forecast(), at: now))
    }

    // testGauges places the AQI on a 0 to 300 scale, clamped at the top.
    func testGauges() {
        let fc = forecast(air: air(150, at: now))
        XCTAssertEqual(GaugeReader.read(.airQuality, fc, at: now)?.fraction ?? -1, 0.5, accuracy: 0.001)
        let high = forecast(air: air(420, at: now, category: "Hazardous"))
        XCTAssertEqual(GaugeReader.read(.airQuality, high, at: now)?.fraction, 1)
        XCTAssertNil(GaugeReader.read(.airQuality, forecast(), at: now))
    }

    // testMoments raises the air widget while the air is unhealthy.
    func testMoments() {
        let bad = forecast(air: air(130, at: now.addingTimeInterval(-3600), category: "Unhealthy for Sensitive Groups"))
        let w = WatchMoments.airUnhealthy(bad, now: now)
        XCTAssertEqual(w?.start, now)
        XCTAssertEqual(w?.end, now.addingTimeInterval(3 * 3600))
        XCTAssertNil(WatchMoments.airUnhealthy(forecast(air: air(69, at: now)), now: now))
    }

    // testRoutesToNow opens air quality on the Now page, where its line is
    // shown.
    func testRoutesToNow() {
        XCTAssertEqual(WatchRoute.target(for: .airQuality).page, .now)
    }

    // testTrimmedKeepsRead keeps the air read in the push the watch gets.
    func testTrimmedKeepsRead() {
        let fc = WatchSync.trimmed(forecast(air: air(69, at: now)), now: now)
        XCTAssertEqual(fc.air?.usAqi, 69)
    }

    // testTakesRule takes a later fetch, another place, or the same fetch
    // with a new read, and refuses an older fetch or a repeat.
    func testTakesRule() {
        let place = SyncPlace(name: "Dallas", lat: 32.78, lon: -96.80, zone: "America/Chicago", isFix: true)
        let other = SyncPlace(name: "Miami", lat: 25.76, lon: -80.19, zone: "America/New_York", isFix: false)
        let bare = ForecastPush(forecast: forecast(), place: place, fetchedAt: now)
        let rich = ForecastPush(forecast: forecast(air: air(69, at: now)), place: place, fetchedAt: now)
        let newer = ForecastPush(forecast: forecast(), place: place, fetchedAt: now.addingTimeInterval(600))
        let older = ForecastPush(forecast: forecast(), place: place, fetchedAt: now.addingTimeInterval(-600))
        XCTAssertTrue(WatchSync.takes(bare, cached: nil))
        XCTAssertTrue(WatchSync.takes(newer, cached: rich))
        XCTAssertFalse(WatchSync.takes(older, cached: bare))
        XCTAssertTrue(WatchSync.takes(rich, cached: bare))
        XCTAssertFalse(WatchSync.takes(rich, cached: rich))
        XCTAssertFalse(WatchSync.takes(bare, cached: rich))
        XCTAssertTrue(WatchSync.takes(ForecastPush(forecast: forecast(), place: other, fetchedAt: older.fetchedAt), cached: bare))
    }

    // testCarryExtras keeps a read that still holds on the watch's own fetch
    // near the same place, and drops it when far or stale.
    func testCarryExtras() {
        let old = forecast(air: air(69, at: now.addingTimeInterval(-3600)))
        let kept = AirReads.carry(into: forecast(), from: old, near: true, now: now)
        XCTAssertEqual(kept.air?.usAqi, 69)
        XCTAssertNil(AirReads.carry(into: forecast(), from: old, near: false, now: now).air)
        let late = AirReads.carry(into: forecast(), from: old, near: true, now: now.addingTimeInterval(3 * 86_400))
        XCTAssertNil(late.air)
    }
}
