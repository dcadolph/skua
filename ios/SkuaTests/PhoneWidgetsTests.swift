import XCTest

@testable import Skua

// PhoneWidgetsTests checks the phone widgets' rules: which designs each
// design widget lists and draws, their timelines, the place a widget
// follows, and the links back into the app.
final class PhoneWidgetsTests: XCTestCase {
    private let now = WatchFixture.now

    override func setUp() {
        PlaceClock.zone = TimeZone(identifier: "UTC")!
    }

    // mine is a saved design of a template.
    private func mine(_ id: String, _ t: DesignTemplate, _ slots: [WeatherMetric]) -> SavedDesign {
        SavedDesign(id: id, name: id, design: Design(t, slots))
    }

    // testShapesListOnlyWhatFits checks each widget lists the person's
    // designs and the presets of its own shapes, theirs first.
    func testShapesListOnlyWhatFits() {
        let saved = [mine("a", .rings, [.uv, .humidity, .temperature]), mine("b", .trio, [.uv, .wind, .gusts]),
                     mine("c", .cornerGauge, [.uv]), mine("d", .line, [.uv, .wind])]
        XCTAssertEqual(PhoneDesigns.own(.rings, saved: saved).map(\.id), ["a", "c"])
        XCTAssertEqual(PhoneDesigns.own(.gauges, saved: saved).map(\.id), ["b"])
        XCTAssertEqual(PhoneDesigns.own(.line, saved: saved).map(\.id), ["d"])
        for shape in PhoneDesignShape.allCases {
            let ready = PhoneDesigns.ready(shape)
            XCTAssertFalse(ready.isEmpty, "\(shape)")
            XCTAssertTrue(ready.allSatisfy { shape.families.contains($0.design.template.family) }, "\(shape)")
            XCTAssertTrue(ready.contains { $0.id == shape.fallbackID }, "\(shape) starts on one of its own")
        }
        XCTAssertEqual(PhoneDesigns.ready(.rings).count, DesignPresets.presets(for: .circular).count
                       + DesignPresets.presets(for: .corner).count)
    }

    // testResolveFallsBackWhenGoneOrWrong checks a widget whose design was
    // deleted, or never suited it, draws the shape's starting design.
    func testResolveFallsBackWhenGoneOrWrong() {
        let saved = [mine("a", .rings, [.uv, .humidity, .temperature]), mine("b", .trio, [.uv, .wind, .gusts])]
        XCTAssertEqual(PhoneDesigns.resolve("a", shape: .rings, saved: saved).id, "a")
        XCTAssertEqual(PhoneDesigns.resolve("b", shape: .gauges, saved: saved).id, "b")
        XCTAssertEqual(PhoneDesigns.resolve("b", shape: .rings, saved: saved).id, PhoneDesignShape.rings.fallbackID)
        XCTAssertEqual(PhoneDesigns.resolve("gone", shape: .gauges, saved: saved).id, PhoneDesignShape.gauges.fallbackID)
        XCTAssertEqual(PhoneDesigns.resolve(nil, shape: .line, saved: saved).id, PhoneDesignShape.line.fallbackID)
        XCTAssertEqual(PhoneDesigns.resolve("preset.k.uv", shape: .rings, saved: []).id, "preset.k.uv")
    }

    // testCornerGaugeDrawsAsRing checks a corner gauge becomes a ring around
    // its own value, and other designs draw as they are.
    func testCornerGaugeDrawsAsRing() {
        XCTAssertEqual(PhoneDesigns.drawn(Design(.cornerGauge, [.uv])), Design(.ring, [.uv, .uv]))
        let trio = Design(.trio, [.uv, .wind, .gusts])
        XCTAssertEqual(PhoneDesigns.drawn(trio), trio)
    }

    // testLegendListsEachMetricOnce checks the Home Screen legend.
    func testLegendListsEachMetricOnce() {
        XCTAssertEqual(PhoneDesigns.legend(Design(.rings, [.temperature, .rainChance, .temperature])),
                       [.temperature, .rainChance])
        XCTAssertEqual(PhoneDesigns.legend(Design(.ring, [.uv, .uv])), [.uv])
    }

    // testTimelineEntries checks a countdown design gets the five-minute
    // entries and others only the hours, all from now on.
    func testTimelineEntries() {
        let plain = PhoneTimeline.dates(now: now, fiveMinute: false)
        XCTAssertEqual(plain.first, now)
        XCTAssertEqual(plain.count, 7)
        XCTAssertEqual(plain.last, now.addingTimeInterval(6 * 3600))
        let rain = PhoneTimeline.dates(now: now, fiveMinute: true)
        XCTAssertTrue(rain.contains(now.addingTimeInterval(25 * 60)))
        XCTAssertEqual(rain, rain.sorted())
        XCTAssertTrue(rain.allSatisfy { $0 >= now })
        XCTAssertEqual(Set(rain).count, rain.count)
    }

    // testReloadSoonerWhenWet checks the reload comes sooner while rain is near.
    func testReloadSoonerWhenWet() {
        let dry = WatchFixture.forecast()
        XCTAssertEqual(PhoneTimeline.reload(dry, now: now), now.addingTimeInterval(1800))
        XCTAssertEqual(PhoneTimeline.reload(nil, now: now), now.addingTimeInterval(1800))
        let minutes = (0..<61).map { i in
            MinutePoint(time: now.addingTimeInterval(Double(i) * 60), mmPerHour: i >= 20 ? 1.5 : 0, chance: i >= 20 ? 1 : 0,
                        kind: i >= 20 ? "rain" : "none")
        }
        XCTAssertEqual(PhoneTimeline.reload(WatchFixture.forecast(minutes: minutes), now: now), now.addingTimeInterval(900))
    }

    // place is a forecast at a longitude whose first day starts at a UTC
    // hour, the way a place's midnight reads in UTC.
    private func place(lon: Double, midnightUTC hour: Int) -> Forecast {
        let start = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 86_400)
                         + Double(hour) * 3600)
        let day = DailyPoint(
            date: start, sunrise: start.addingTimeInterval(7 * 3600), sunset: start.addingTimeInterval(18 * 3600),
            condition: "Clear", highC: 20, lowC: 10, apparentHighC: nil, apparentLowC: nil, uvIndexMax: 5,
            precipSumMM: nil, windMaxKph: nil, windGustMaxKph: nil, daylightSec: nil, precipProb: 0)
        return Forecast(
            source: "test", location: Location(lat: 0, lon: lon), moon: nil, yesterday: nil,
            current: WatchFixture.current(), minutely: nil, hourly: [], daily: [day], minutes: nil)
    }

    // testZoneFromTheForecast checks a saved place's zone is read from its
    // days, east or west of Greenwich, and nil without days.
    func testZoneFromTheForecast() {
        XCTAssertEqual(PlaceClock.inferred(place(lon: -80.19, midnightUTC: 5))?.secondsFromGMT(), -5 * 3600)
        XCTAssertEqual(PlaceClock.inferred(place(lon: 139.69, midnightUTC: 15))?.secondsFromGMT(), 9 * 3600)
        XCTAssertEqual(PlaceClock.inferred(place(lon: 174.76, midnightUTC: 11))?.secondsFromGMT(), 13 * 3600)
        XCTAssertEqual(PlaceClock.inferred(place(lon: -155.58, midnightUTC: 10))?.secondsFromGMT(), -10 * 3600)
        XCTAssertEqual(PlaceClock.inferred(place(lon: -0.13, midnightUTC: 0))?.secondsFromGMT(), 0)
        XCTAssertNil(PlaceClock.inferred(WatchFixture.forecast(daily: [])))
    }
}
