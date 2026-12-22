import XCTest

@testable import Skua

// WatchRouteTests checks where a tap on a watch complication lands and the
// links that carry it.
final class WatchRouteTests: XCTestCase {
    // testRainKindsOpenTheRainPage checks both rain metrics ask for the rain
    // page, each with its own fallback.
    func testRainKindsOpenTheRainPage() {
        XCTAssertEqual(WatchRoute.target(for: .rainNextHour), .init(page: .rain, fallback: .now))
        XCTAssertEqual(WatchRoute.target(for: .rainChance), .init(page: .rain, fallback: .hours))
    }

    // testEveryMetricHasAPage checks the other metrics land where their data
    // is shown.
    func testEveryMetricHasAPage() {
        for m in WeatherMetric.allCases {
            let t = WatchRoute.target(for: m)
            switch m {
            case .rainNextHour, .rainChance: XCTAssertEqual(t.page, .rain, "\(m)")
            case .temperature, .feelsLike, .uv, .wind, .gusts, .humidity, .dewPoint, .pressure, .cloudCover, .bestHour:
                XCTAssertEqual(t.page, .hours, "\(m)")
            case .highLow, .sun, .moon: XCTAssertEqual(t.page, .days, "\(m)")
            default: XCTAssertEqual(t.page, .now, "\(m)")
            }
            XCTAssertNotEqual(t.fallback, .rain, "\(m) falls back to a page that is always shown")
        }
    }

    // testDesignOpensByItsFirstSlot checks a design opens where its first
    // slot's metric does.
    func testDesignOpensByItsFirstSlot() {
        XCTAssertEqual(WatchRoute.target(for: Design(.trio, [.uv, .rainChance, .wind])).page, .hours)
        XCTAssertEqual(WatchRoute.target(for: Design(.ring, [.rainNextHour, .rainNextHour])).page, .rain)
        XCTAssertEqual(WatchRoute.target(for: Design(.pair, [.sun, .moon])).page, .days)
    }

    // testLinksRoundTrip checks every target survives its link.
    func testLinksRoundTrip() {
        for m in WeatherMetric.allCases {
            let t = WatchRoute.target(for: m)
            XCTAssertEqual(WatchRoute.parse(WatchRoute.url(t)), t, "\(m)")
        }
        XCTAssertEqual(WatchRoute.url(for: .rainChance).absoluteString, "skua://watch/rain?else=hours")
        XCTAssertEqual(WatchRoute.url(for: .uv).absoluteString, "skua://watch/hours")
    }

    // testParseRejectsOtherLinks checks links that are not for the watch, or
    // name no page, are ignored.
    func testParseRejectsOtherLinks() {
        XCTAssertNil(WatchRoute.parse(URL(string: "skua://watch/radar")!))
        XCTAssertNil(WatchRoute.parse(URL(string: "skua://place/rain")!))
        XCTAssertNil(WatchRoute.parse(URL(string: "https://watch/rain")!))
        XCTAssertEqual(WatchRoute.parse(URL(string: "skua://watch/days?else=nowhere")!), .init(page: .days, fallback: .days))
    }

    // testLandingFallsBackWhenNoRain checks the rain page is only opened
    // while it is shown.
    func testLandingFallsBackWhenNoRain() {
        let chance = WatchRoute.target(for: .rainChance)
        XCTAssertEqual(WatchRoute.landing(chance, rainShown: true), .rain)
        XCTAssertEqual(WatchRoute.landing(chance, rainShown: false), .hours)
        XCTAssertEqual(WatchRoute.landing(WatchRoute.target(for: .rainNextHour), rainShown: false), .now)
        XCTAssertEqual(WatchRoute.landing(.init(page: .rain, fallback: .rain), rainShown: false), .now)
        XCTAssertEqual(WatchRoute.landing(WatchRoute.target(for: .moon), rainShown: false), .days)
    }
}
