import XCTest

@testable import SkuaWatch

// WatchWarningsTests covers the watch's own official warnings: reading the
// Weather Service's answer as the core does, when it asks, and what it keeps.
// Every answer is recorded, so nothing here reaches the service.
@MainActor
final class WatchWarningsTests: XCTestCase {
    // Failure is a check that did not come back.
    private struct Failure: Error {}

    // Service answers asks from a list and counts them.
    private actor Service {
        // answers are what each ask gets, in turn, nil for a failure.
        private var answers: [[WeatherAlert]?]
        // count is how many asks came.
        private(set) var count = 0

        init(_ answers: [[WeatherAlert]?]) { self.answers = answers }

        // next answers one ask.
        func next() throws -> [WeatherAlert] {
            count += 1
            guard !answers.isEmpty, let got = answers.removeFirst() else { throw Failure() }
            return got
        }
    }

    private let austin = (lat: 30.27, lon: -97.74)
    private let miami = (lat: 25.76, lon: -80.19)

    // recorded reads a file from the repository's testdata.
    private func recorded(_ name: String) throws -> Data {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: root.appendingPathComponent("testdata/\(name)"))
    }

    // warning is a warning with an end, nil for none stated.
    private func warning(_ event: String, ends: Date?) -> WeatherAlert {
        WeatherAlert(event: event, headline: event + " issued", severity: "Severe", urgency: "", area: "Travis, TX",
                     onset: .distantPast, ends: ends ?? .distantPast, description: "", instruction: "Go in.")
    }

    // desk is a set of warnings answered by a service and kept in memory.
    private func desk(_ service: Service, file: URL? = nil) -> WatchWarnings {
        WatchWarnings(file: file) { _, _ in try await service.next() }
    }

    // testReadsAsTheCoreDoes holds the watch's decoder to the core's own
    // reading of the same recorded answer.
    func testReadsAsTheCoreDoes() throws {
        let got = try NationalWeatherService.read(try recorded("nws_alerts.json"), status: 200)
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let want = try d.decode(Alerts.self, from: try recorded("nws_alerts_core.json")).alerts
        XCTAssertEqual(got.count, 6)
        XCTAssertEqual(got.map(\.id), want.map(\.id))
        XCTAssertEqual(got.map(\.severity), want.map(\.severity))
        XCTAssertEqual(got.map(\.area), want.map(\.area))
        XCTAssertEqual(got.map(\.headline), want.map(\.headline))
        XCTAssertEqual(got.map(\.onset), want.map(\.onset))
        XCTAssertEqual(got.map(\.end), want.map(\.end))
        XCTAssertEqual(got.map(\.instruction), want.map(\.instruction))
        XCTAssertFalse(got.contains { $0.end == nil }, "a null ends falls back to the expiry")
        XCTAssertTrue(got.contains { $0.instruction.isEmpty }, "a null instruction is empty")
    }

    // testLeavesOutWhatIsOver holds the watch to the core's list for an answer
    // with replaced, canceled, and test notices among warnings that stand, and
    // checks an answer of only such notices is a good, empty one.
    func testLeavesOutWhatIsOver() throws {
        let got = try NationalWeatherService.read(try recorded("nws_alerts_over.json"), status: 200)
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let want = try d.decode(Alerts.self, from: try recorded("nws_alerts_over_core.json")).alerts
        XCTAssertEqual(got.map(\.id), want.map(\.id))
        XCTAssertEqual(got.map(\.event), ["Gale Warning", "No Urgency", "No Status", "Unknown Values"])
        let over = #"{"features":[{"properties":{"event":"Storm Watch","severity":"Severe","urgency":"Past"}}]}"#
        XCTAssertTrue(try NationalWeatherService.read(Data(over.utf8), status: 200).isEmpty)
    }

    // testReadsTheEdges covers an empty list, a place not covered, an answer
    // that says nothing, and times that are missing or malformed.
    func testReadsTheEdges() throws {
        XCTAssertTrue(try NationalWeatherService.read(Data(#"{"features":[]}"#.utf8), status: 200).isEmpty)
        XCTAssertTrue(try NationalWeatherService.read(Data("{}".utf8), status: 400).isEmpty)
        XCTAssertThrowsError(try NationalWeatherService.read(Data(#"{"features":[]}"#.utf8), status: 500))
        XCTAssertThrowsError(try NationalWeatherService.read(Data("<html>busy</html>".utf8), status: 200))
        XCTAssertThrowsError(try NationalWeatherService.read(Data("{}".utf8), status: 200), "no list is not an all clear")
        let bare = #"{"features":[{"properties":{"event":"Tornado Warning","ends":"soon","expires":null}}]}"#
        let got = try XCTUnwrap(try NationalWeatherService.read(Data(bare.utf8), status: 200).first)
        XCTAssertEqual(got.event, "Tornado Warning")
        XCTAssertNil(got.end)
        XCTAssertTrue(got.stands(at: Date()))
    }

    // testRequestSaysOnlyWhere checks the ask carries the point, the app's
    // name, and nothing of the person's.
    func testRequestSaysOnlyWhere() {
        let r = NationalWeatherService.request(lat: 30.267153, lon: -97.743057)
        XCTAssertEqual(r.url?.absoluteString, "https://api.weather.gov/alerts/active?point=30.2672,-97.7431")
        XCTAssertEqual(r.allHTTPHeaderFields, [
            "User-Agent": "skua (skuaweather.com, hello@skuaweather.com)", "Accept": "application/geo+json",
            "Accept-Language": "en-US",
        ])
    }

    // testAsksAtMostEveryFiveMinutes checks the limit for one place, and that
    // a refresh by hand and another place both pass it.
    func testAsksAtMostEveryFiveMinutes() async {
        let service = Service([[], [], [], []])
        let w = desk(service)
        let start = Date()
        func ask(_ p: (lat: Double, lon: Double), after: TimeInterval, byHand: Bool = false) async -> Int {
            w.check(lat: p.lat, lon: p.lon, byHand: byHand, now: start.addingTimeInterval(after))
            await w.asking?.value
            return await service.count
        }
        let first = await ask(austin, after: 0)
        XCTAssertEqual(first, 1)
        let soon = await ask(austin, after: 299)
        XCTAssertEqual(soon, 1)
        let byHand = await ask(austin, after: 299, byHand: true)
        XCTAssertEqual(byHand, 2)
        let due = await ask(austin, after: 599)
        XCTAssertEqual(due, 3)
        let elsewhere = await ask(miami, after: 600)
        XCTAssertEqual(elsewhere, 4)
    }

    // testFailedCheckKeepsTheWarning checks a failed check leaves a standing
    // warning up and says so, across a relaunch too.
    func testFailedCheckKeepsTheWarning() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let service = Service([[warning("Tornado Warning", ends: Date().addingTimeInterval(1800))], nil, []])
        let w = desk(service, file: file)
        w.show(lat: austin.lat, lon: austin.lon)
        w.check(lat: austin.lat, lon: austin.lon)
        await w.asking?.value
        XCTAssertEqual(w.standing.map(\.event), ["Tornado Warning"])
        XCTAssertFalse(w.unchecked)
        w.check(lat: austin.lat, lon: austin.lon, byHand: true)
        await w.asking?.value
        XCTAssertEqual(w.standing.map(\.event), ["Tornado Warning"])
        XCTAssertTrue(w.unchecked)
        let relaunched = desk(service, file: file)
        relaunched.show(lat: austin.lat, lon: austin.lon)
        XCTAssertEqual(relaunched.standing.map(\.event), ["Tornado Warning"])
        XCTAssertTrue(relaunched.unchecked)
        // The next check that works has the last word.
        relaunched.check(lat: austin.lat, lon: austin.lon, byHand: true)
        await relaunched.asking?.value
        XCTAssertTrue(relaunched.standing.isEmpty)
        XCTAssertFalse(relaunched.unchecked)
    }

    // testEndedWarningGoes checks an ended warning is not shown, one leaves by
    // itself when it ends, and one with no stated end stays.
    func testEndedWarningGoes() async throws {
        let now = Date()
        let w = desk(Service([[
            warning("Flood Warning", ends: now.addingTimeInterval(-60)),
            warning("Tornado Warning", ends: now.addingTimeInterval(3)), warning("Heat Advisory", ends: nil),
        ]]))
        w.show(lat: austin.lat, lon: austin.lon)
        w.check(lat: austin.lat, lon: austin.lon)
        await w.asking?.value
        XCTAssertEqual(w.standing.map(\.event), ["Tornado Warning", "Heat Advisory"])
        for _ in 0..<80 where w.standing.count > 1 { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(w.standing.map(\.event), ["Heat Advisory"])
    }

    // testAnotherPlaceClears checks a place about two kilometers off or more
    // never shows the old place's warnings, even when its own check fails.
    func testAnotherPlaceClears() async {
        let w = desk(Service([[warning("Tornado Warning", ends: nil)], nil]))
        w.show(lat: austin.lat, lon: austin.lon)
        w.check(lat: austin.lat, lon: austin.lon)
        await w.asking?.value
        w.show(lat: austin.lat + 0.019, lon: austin.lon)
        XCTAssertEqual(w.standing.count, 1)
        w.check(lat: austin.lat + 0.021, lon: austin.lon)
        w.show(lat: austin.lat + 0.021, lon: austin.lon)
        XCTAssertTrue(w.standing.isEmpty)
        XCTAssertFalse(w.unchecked, "nothing has failed while the ask is on its way")
        await w.asking?.value
        XCTAssertTrue(w.standing.isEmpty)
        XCTAssertTrue(w.unchecked)
    }

    // testPhonesWordIsRemembered checks the phone's claims keep the watch from
    // posting the same warnings.
    func testPhonesWordIsRemembered() {
        let before = WatchPrefs.warned
        defer { WatchPrefs.warned = before }
        WatchPrefs.warned = []
        let all = [warning("Tornado Warning", ends: nil), warning("Flood Warning", ends: nil), warning("Storm Warning", ends: nil)]
        WatchLink.shared.receive(WatchSync.pack(WarningClaim(ids: [all[0].id]), as: WatchSync.warningKey))
        XCTAssertEqual(WatchPrefs.warned, [all[0].id])
        WatchLink.shared.receive(WatchSync.pack(WarningClaim(ids: [all[0].id, all[1].id]), as: WatchSync.warningKey))
        let due = WarningAlert.due(all, enabled: true, defers: false, seen: WatchPrefs.warned, now: Date())
        XCTAssertEqual(due.map(\.event), ["Storm Warning"])
    }

    // testClaimsWaitForTheLink checks a warning posted before the link to the
    // phone is up is still claimed later.
    func testClaimsWaitForTheLink() {
        let before = WatchPrefs.unclaimed
        defer { WatchPrefs.unclaimed = before }
        WatchPrefs.unclaimed = []
        WatchLink.shared.claim(["a"], up: false)
        WatchLink.shared.claim(["b"], up: false)
        WatchLink.shared.claim([], up: false)
        XCTAssertEqual(WatchPrefs.unclaimed, ["a", "b"])
        WatchLink.shared.claim([], up: true)
        XCTAssertEqual(WatchPrefs.unclaimed, [])
    }

    // testLateAnswerForTheOldPlaceIsDropped checks an ask overtaken by a move
    // never lands.
    func testLateAnswerForTheOldPlaceIsDropped() async {
        let old = warning("Tornado Warning", ends: nil)
        let texas = austin
        let w = WatchWarnings(file: nil) { lat, _ in
            guard lat == texas.lat else { return [] }
            try? await Task.sleep(for: .milliseconds(300))
            return [old]
        }
        w.check(lat: austin.lat, lon: austin.lon)
        let first = w.asking
        w.show(lat: miami.lat, lon: miami.lon)
        w.check(lat: miami.lat, lon: miami.lon)
        await w.asking?.value
        await first?.value
        XCTAssertTrue(w.standing.isEmpty)
        XCTAssertFalse(w.unchecked)
    }

    // testWarningsNeverWaitForTheWeather checks a place moved to shows its
    // warnings before its forecast lands, says which place they are for, and
    // tells their times on that place's clock.
    func testWarningsNeverWaitForTheWeather() async throws {
        let east = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let w = desk(Service([[], [warning("Tornado Warning", ends: nil)]]))
        w.show(lat: austin.lat, lon: austin.lon)
        w.check(lat: austin.lat, lon: austin.lon)
        await w.asking?.value
        w.follow(.init(lat: austin.lat + 0.01, lon: austin.lon, zone: .current))
        XCTAssertNil(w.elsewhere, "the forecast on screen still holds there")
        let spot = WatchWarnings.Spot(lat: miami.lat, lon: miami.lon, name: "Miami")
        w.follow(spot)
        w.check(lat: miami.lat, lon: miami.lon)
        await w.asking?.value
        XCTAssertEqual(w.standing.map(\.event), ["Tornado Warning"])
        XCTAssertEqual(w.elsewhere?.words, "For Miami")
        XCTAssertEqual(w.clock, .unsure)
        w.learn(east, for: spot)
        XCTAssertEqual(w.clock, WarningClock(zone: east))
        w.show(lat: miami.lat, lon: miami.lon)
        XCTAssertEqual(w.standing.map(\.event), ["Tornado Warning"])
        XCTAssertNil(w.elsewhere)
        XCTAssertEqual(w.clock, .shownPlace)
        w.follow(.init(lat: austin.lat, lon: austin.lon, zone: .current))
        XCTAssertEqual(w.elsewhere?.words, "Where you are now")
        w.learn(east, for: spot)
        XCTAssertEqual(w.clock, WarningClock(zone: .current), "a late zone for an old place is dropped")
    }

    // testWarningsWithNoForecast checks warnings stand before any forecast, with
    // nothing on screen to tell them apart from.
    func testWarningsWithNoForecast() async {
        let w = desk(Service([[warning("Tornado Warning", ends: nil)], nil]))
        w.follow(.init(lat: austin.lat, lon: austin.lon, zone: .current))
        w.check(lat: austin.lat, lon: austin.lon)
        await w.asking?.value
        XCTAssertEqual(w.standing.map(\.event), ["Tornado Warning"])
        XCTAssertNil(w.elsewhere)
        w.check(lat: austin.lat, lon: austin.lon, byHand: true)
        await w.asking?.value
        XCTAssertEqual(w.standing.count, 1)
        XCTAssertTrue(w.unchecked)
    }
}
