import XCTest

@testable import SkuaWatch

// WarningWordsTests covers what the watch says about official warnings.
final class WarningWordsTests: XCTestCase {
    // now is 6:00 AM on Friday, January 15, 2027, in Austin.
    private let now = Date(timeIntervalSince1970: 1_800_014_400)

    override func setUp() {
        PlaceClock.zone = TimeZone(identifier: "America/Chicago")!
    }

    override func tearDown() {
        PlaceClock.zone = TimeZone(identifier: "UTC")!
    }

    // warning is a warning ending some hours from now, nil for none stated.
    private func warning(_ event: String, hours: Double?, instruction: String = "") -> WeatherAlert {
        WeatherAlert(event: event, headline: event + " issued", severity: "Severe", urgency: "", area: "Travis, TX",
                     onset: .distantPast, ends: hours.map { now.addingTimeInterval($0 * 3600) } ?? .distantPast,
                     description: "", instruction: instruction)
    }

    // plain swaps the narrow space the system puts before AM and PM.
    private func plain(_ s: String?) -> String? { s?.replacingOccurrences(of: "\u{202F}", with: " ") }

    // testOneWarning checks one warning's line and end.
    func testOneWarning() {
        let one = [warning("Tornado Warning", hours: 12.75)]
        XCTAssertNil(WarningWords.more(one))
        XCTAssertEqual(plain(WarningWords.until(one[0], now: now)), "Until 6:45 PM")
        XCTAssertEqual(plain(WarningWords.spoken(one, now: now)), "Tornado Warning, until 6:45 PM.")
    }

    // testThreeWarnings checks the worst is named and the rest are counted.
    func testThreeWarnings() {
        let three = [warning("Tornado Warning", hours: 12.75), warning("Flood Watch", hours: 30), warning("Wind Advisory", hours: 2)]
        XCTAssertEqual(WarningWords.more(three), "+2")
        XCTAssertEqual(plain(WarningWords.spoken(three, now: now)), "Tornado Warning, until 6:45 PM. 2 more.")
    }

    // testNoEnd checks a warning with no stated end says nothing about one.
    func testNoEnd() {
        let open = warning("Flood Warning", hours: nil)
        XCTAssertNil(WarningWords.until(open, now: now))
        XCTAssertEqual(WarningWords.spoken([open], now: now), "Flood Warning.")
    }

    // testEndOnAnotherDay checks the day is added, by the place's clock, and the
    // date a week or more off.
    func testEndOnAnotherDay() {
        let tomorrow = warning("Flood Warning", hours: 25)
        XCTAssertEqual(plain(WarningWords.until(tomorrow, now: now)), "Until Sat 7:00 AM")
        XCTAssertEqual(plain(WarningWords.spoken([tomorrow], now: now)), "Flood Warning, until Saturday 7:00 AM.")
        XCTAssertEqual(plain(WarningWords.until(warning("Flood Warning", hours: 24 * 7), now: now)), "Until Jan 22 6:00 AM")
        PlaceClock.zone = TimeZone(identifier: "Asia/Tokyo")!
        XCTAssertEqual(plain(WarningWords.until(warning("Flood Warning", hours: 4), now: now)), "Until Sat 1:00 AM")
    }

    // testAdvice checks the office's line breaks are rejoined, and that the
    // headline stands in when it says nothing to do.
    func testAdvice() {
        let told = warning("Flood Warning", hours: 1, instruction: "Turn around, don't\ndrown.\n\nStay home.\n")
        XCTAssertEqual(WarningWords.advice(told), "Turn around, don't drown.\n\nStay home.")
        XCTAssertEqual(WarningWords.advice(warning("Flood Warning", hours: 1)), "Flood Warning issued")
    }

    // testElsewhere checks what VoiceOver adds when the page shows another
    // place, and that the end is told on the warned place's clock.
    func testElsewhere() throws {
        let one = [warning("Tornado Warning", hours: 12.75)]
        let west = WarningClock(zone: try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles")))
        XCTAssertEqual(
            plain(WarningWords.spoken(one, now: now, elsewhere: "Where you are now")),
            "Tornado Warning, until 6:45 PM. Where you are now.")
        XCTAssertEqual(
            plain(WarningWords.spoken(one, now: now, on: west, elsewhere: "For Eugene")),
            "Tornado Warning, until 4:45 PM. For Eugene.")
        XCTAssertEqual(plain(WarningWords.until(one[0], now: now, on: west)), "Until 4:45 PM")
        // 1:00 AM on Saturday in Austin is still Friday in Eugene.
        XCTAssertEqual(plain(WarningWords.until(warning("Flood Warning", hours: 19), now: now, on: west)), "Until 11:00 PM")
        let stated = WarningClock(zone: west.zone, stated: true)
        XCTAssertEqual(plain(WarningWords.until(one[0], now: now, on: stated)), "Until 4:45 PM PST")
    }

    // testAlertNote checks what Settings says about a phone that may not post,
    // by the watch's own permission and Skua's switch.
    func testAlertNote() {
        func note(phone: Bool?, watch: Bool?, on: Bool = true) -> String? {
            let s = SyncSettings(imperial: true, severeAlerts: on, rainAlerts: true, changedAt: now)
            let c = PhoneContext(settings: s, shown: nil, places: [], sentAt: now, mayPost: phone)
            return SettingsView.alertNote(c, settings: s, mayPost: watch, now: now)
        }
        let how = " You can turn them on in Skua's settings on your iPhone."
        XCTAssertEqual(note(phone: false, watch: true),
                       "Your iPhone can't post notifications for Skua, so the watch posts rain alerts and warnings itself." + how)
        XCTAssertEqual(note(phone: false, watch: false),
                       "Neither your iPhone nor your watch can post notifications for Skua, so no alerts will arrive." + how)
        XCTAssertNil(note(phone: false, watch: nil))
        XCTAssertNil(note(phone: false, watch: true, on: false))
        XCTAssertNil(note(phone: false, watch: false, on: false))
        XCTAssertEqual(note(phone: true, watch: true)?.hasPrefix("Your iPhone sends rain alerts"), true)
        XCTAssertEqual(note(phone: nil, watch: true)?.hasPrefix("Your iPhone sends rain alerts"), true)
    }
}
