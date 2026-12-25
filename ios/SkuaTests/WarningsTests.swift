import CoreLocation
import XCTest

@testable import Skua

// WarningsTests covers how the official warnings on screen come and go.
@MainActor
final class WarningsTests: XCTestCase {
    private let austin = CLLocationCoordinate2D(latitude: 30.27, longitude: -97.74)

    // reply is the core's answer holding warnings, each an event and its end,
    // nil for none stated, which the core sends as the year 1.
    private func reply(_ warnings: [(String, Date?)]) throws -> String {
        let list = warnings.map { event, ends in
            ["event": event, "headline": event + " issued", "severity": "Severe", "urgency": "Immediate",
             "area": "Travis, TX", "onset": "2026-01-01T00:00:00Z",
             "ends": ends?.formatted(.iso8601) ?? "0001-01-01T00:00:00Z", "description": "", "instruction": "Go in."]
        }
        return try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: ["alerts": list]), encoding: .utf8))
    }

    // store is a store showing Austin.
    private func store() -> WeatherStore {
        let s = WeatherStore()
        s.use(austin, name: "Austin")
        return s
    }

    // Held is an answer that has not come, until it is let go and fails.
    private actor Held {
        // open reports whether it was let go.
        private var open = false
        // waiting resumes whoever waits for it.
        private var waiting: [CheckedContinuation<Void, Never>] = []

        // answer waits to be let go, then fails.
        func answer<T>() async throws -> T {
            if !open { await withCheckedContinuation { waiting.append($0) } }
            throw URLError(.timedOut)
        }

        // letGo ends the wait.
        func letGo() {
            open = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    // testWarningsWaitForNothing checks a warning is on the page and offered for
    // posting while the forecast, the history, and the wildlife are still out.
    func testWarningsWaitForNothing() async throws {
        let held = Held()
        let json = try reply([("Tornado Warning", Date().addingTimeInterval(1800))])
        let feeds = WeatherFeeds(
            forecast: { _, _ in try await held.answer() }, air: { _, _ in throw URLError(.timedOut) },
            warnings: { _, _ in json }, radar: { throw URLError(.timedOut) },
            tides: { _, _ in throw URLError(.timedOut) }, lightning: { _, _ in throw URLError(.timedOut) },
            aurora: { _, _ in throw URLError(.timedOut) }, marine: { _, _ in throw URLError(.timedOut) },
            fact: { _, _ in throw URLError(.timedOut) }, history: { _, _ in try await held.answer() },
            wildlife: { _, _ in try await held.answer() })
        var offered: [[String]] = []
        let s = WeatherStore(feeds: feeds) { alerts, _ in
            offered.append(alerts.map(\.event))
            return true
        }
        s.use(austin, name: "Austin", deviceFix: true)
        let load = Task { await s.load(level: "off") }
        for _ in 0..<30 where offered.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(s.alerts.map(\.event), ["Tornado Warning"])
        XCTAssertEqual(offered, [["Tornado Warning"]])
        await held.letGo()
        await load.value
        XCTAssertEqual(offered, [["Tornado Warning"]], "offered once a load")
    }

    // testFailedCheckKeepsTheWarning checks a check that fails leaves a standing
    // warning up.
    func testFailedCheckKeepsTheWarning() throws {
        let s = store()
        s.takeWarnings(try reply([("Tornado Warning", Date().addingTimeInterval(1800))]))
        XCTAssertEqual(s.alerts.map(\.event), ["Tornado Warning"])
        XCTAssertFalse(s.warningsUnchecked)
        for bad in [nil, "", "<html>busy</html>"] {
            s.takeWarnings(bad)
            XCTAssertEqual(s.alerts.map(\.event), ["Tornado Warning"])
            XCTAssertTrue(s.warningsUnchecked)
        }
        // The next check that works has the last word.
        s.takeWarnings(try reply([]))
        XCTAssertTrue(s.alerts.isEmpty)
        XCTAssertFalse(s.warningsUnchecked)
    }

    // testEndedWarningGoes checks an ended warning is never shown, one that ends
    // while kept goes, and one with no stated end stays.
    func testEndedWarningGoes() throws {
        let s = store()
        let now = Date()
        s.takeWarnings(try reply([
            ("Flood Warning", now.addingTimeInterval(-60)), ("Tornado Warning", now.addingTimeInterval(600)),
            ("Heat Advisory", nil),
        ]))
        XCTAssertEqual(s.alerts.map(\.event), ["Tornado Warning", "Heat Advisory"])
        s.takeWarnings(nil)
        s.dropEnded(now: now.addingTimeInterval(599))
        XCTAssertEqual(s.alerts.map(\.event), ["Tornado Warning", "Heat Advisory"])
        s.dropEnded(now: now.addingTimeInterval(601))
        XCTAssertEqual(s.alerts.map(\.event), ["Heat Advisory"])
        XCTAssertTrue(s.warningsUnchecked)
    }

    // testWarningGoesOnTime checks a warning leaves by itself when it ends.
    func testWarningGoesOnTime() async throws {
        let s = store()
        s.takeWarnings(try reply([("Tornado Warning", Date().addingTimeInterval(3))]))
        XCTAssertEqual(s.alerts.count, 1)
        for _ in 0..<80 where !s.alerts.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(s.alerts.isEmpty)
    }

    // testUncoveredPlaceSaysNothing checks the empty answer for a place outside
    // the Weather Service is not a failed check.
    func testUncoveredPlaceSaysNothing() {
        let s = store()
        s.takeWarnings(#"{"alerts":[]}"#)
        XCTAssertTrue(s.alerts.isEmpty)
        XCTAssertFalse(s.warningsUnchecked)
    }

    // testAnotherPlaceClears checks the old place's warnings and its failed check
    // go at once with the place.
    func testAnotherPlaceClears() throws {
        let s = store()
        s.takeWarnings(try reply([("Tornado Warning", nil)]))
        s.takeWarnings(nil)
        s.use(CLLocationCoordinate2D(latitude: 25.76, longitude: -80.19), name: "Miami")
        XCTAssertTrue(s.alerts.isEmpty)
        XCTAssertFalse(s.warningsUnchecked)
        s.takeWarnings(nil)
        XCTAssertTrue(s.alerts.isEmpty)
    }

    // testStandingAlertsKeepTheCoresWords checks the JSON left for the warning's
    // voice keeps the core's own times.
    func testStandingAlertsKeepTheCoresWords() throws {
        let now = Date()
        let json = try reply([("Flood Warning", now.addingTimeInterval(-60)), ("Heat Advisory", nil)])
        let left = SkuaClient.standingAlerts(json, now: now)
        XCTAssertFalse(left.contains("Flood Warning"))
        XCTAssertTrue(left.contains("0001-01-01T00:00:00Z"))
        let all = try reply([("Heat Advisory", nil)])
        XCTAssertEqual(SkuaClient.standingAlerts(all, now: now), all)
    }
}
