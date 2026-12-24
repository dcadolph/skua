import XCTest

// WalkTests goes through Skua's first launch on a fresh install, once with
// every yes and once with every no, and saves a picture of each step. Run it
// through walk.sh, which erases the app before each.
final class WalkTests: XCTestCase {
    // springboard owns the system's questions.
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private let app = XCUIApplication()

    // The titles of the cards, as the design words them.
    private static let placeTitle = "Where should Skua look?"
    private static let offTitle = "Location is off for Skua"
    private static let lostTitle = "Skua can't find you yet"
    private static let alertsTitle = "Want a heads-up?"
    private static let calendarTitle = "Put your own day in here"

    // plansLayout is a saved layout of the Plans card alone, as the launch
    // arguments spell stored data.
    private static let plansLayout: String = {
        let id = "7B1D2C54-6E0F-4B53-9C1A-2F8E5D3A9B10"
        let json = """
            {"active":"\(id)","layouts":[{"id":"\(id)","name":"Plans","components":\
            [{"id":"\(id)","kind":"plans","on":true,"config":{}}]}]}
            """
        return "<" + json.utf8.map { String(format: "%02x", $0) }.joined() + ">"
    }()

    // largest starts the app at the largest text size.
    private static let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    override func setUp() {
        continueAfterFailure = false
    }

    // testEveryYes says yes to the place, the alerts, and the calendar, and
    // checks each ask waits its turn and none comes back.
    func testEveryYes() {
        launch(Self.largest)
        see(Self.placeTitle)
        shoot("yes-0-place-largest")
        launch()
        see(Self.placeTitle)
        noQuestion()
        dontSee(Self.alertsTitle)
        dontSee(Self.calendarTitle)
        shoot("yes-1-place")
        tab("Radar")
        see(Self.placeTitle)
        shoot("yes-2-radar")
        tab("Skua")
        see(Self.placeTitle)
        shoot("yes-3-skua")
        tab("Forecast")
        tap("Use my location")
        answer("Allow While Using App")
        see(Self.alertsTitle, within: 90)
        dontSee(Self.calendarTitle)
        noQuestion()
        shoot("yes-4-alerts")
        launch(Self.largest)
        see(Self.alertsTitle, within: 90)
        reach("Turn on alerts")
        shoot("yes-5-alerts-largest")
        launch()
        see(Self.alertsTitle, within: 90)
        reach("Turn on alerts")
        tap("Turn on alerts")
        answer("Allow")
        gone(Self.alertsTitle)
        reach("Connect calendar")
        shoot("yes-6-calendar")
        tap("Connect calendar")
        answer("Allow Full Access")
        gone(Self.calendarTitle)
        shoot("yes-7-connected")
        launch()
        openSettings()
        see("Connected")
        XCTAssertEqual(switchValue("Severe weather alerts"), "1")
        XCTAssertEqual(switchValue("Rain starting soon"), "1")
        XCTAssertEqual(switchValue("Rain countdown"), "1")
        shoot("yes-8-settings")
        launch()
        Thread.sleep(forTimeInterval: 8)
        for title in [Self.placeTitle, Self.alertsTitle, Self.calendarTitle] { dontSee(title) }
        noQuestion()
    }

    // testEveryNo says no to everything, chooses a place by hand, and checks
    // each no is respected and shown.
    func testEveryNo() {
        launch()
        tap("Use my location")
        answer("Don’t Allow")
        see(Self.offTitle)
        shoot("no-1-off")
        chooseEugene()
        gone(Self.offTitle)
        reach("Connect calendar", within: 90)
        dontSee(Self.alertsTitle)
        shoot("no-2-calendar")
        tap("Connect calendar")
        answer("Don’t Allow")
        gone(Self.calendarTitle)

        launch()
        tap("My location")
        XCTAssertTrue(app.alerts[Self.offTitle].waitForExistence(timeout: 10), "My location did nothing")
        shoot("no-3-my-location")
        app.alerts.buttons["Cancel"].tap()
        // The place search has its own way to the same alert.
        app.buttons.matching(identifier: "magnifyingglass").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Locations"].waitForExistence(timeout: 10))
        // The page behind the search has a button of the same name.
        let here = app.buttons.matching(identifier: "My location").allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(here, "no My location in the search")
        here?.tap()
        XCTAssertTrue(app.alerts[Self.offTitle].waitForExistence(timeout: 10), "the search's My location did nothing")
        app.alerts.buttons["Cancel"].tap()

        openSettings()
        XCTAssertEqual(switchValue("Severe weather alerts"), "0")
        XCTAssertFalse(app.switches.matching(NSPredicate(format: "label CONTAINS 'Rain starting soon'")).firstMatch.isEnabled)
        XCTAssertEqual(switchValue("Rain countdown"), "0")
        XCTAssertFalse(app.switches.matching(NSPredicate(format: "label CONTAINS 'Rain countdown'")).firstMatch.isEnabled)
        shoot("no-4-settings")
        flip("Severe weather alerts")
        answer("Don’t Allow")
        see("Notifications are off for Skua in your device's settings.")
        XCTAssertEqual(switchValue("Severe weather alerts"), "0")
        shoot("no-5-settings-refused")
    }

    // testLost allows location on a phone with no position, chooses a place, and
    // checks a tap on My location says it failed, each time, and moves nothing.
    func testLost() {
        launch()
        tap("Use my location")
        answer("Allow While Using App")
        see(Self.lostTitle, within: 40)
        shoot("lost-1-card")
        chooseEugene()
        gone(Self.lostTitle)
        let alert = app.alerts[Self.lostTitle]
        XCTAssertFalse(alert.waitForExistence(timeout: 17), "picking a place left an alert")
        tap("My location")
        shoot("lost-2-looking")
        for step in ["lost-3-alert", "lost-4-again"] {
            XCTAssertTrue(alert.waitForExistence(timeout: 30), "My location did nothing: \(step)")
            XCTAssertTrue(alert.staticTexts["Still showing Eugene."].exists)
            shoot(step)
            if step == "lost-3-alert" {
                alert.buttons["Try again"].tap()
                XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
            }
        }
        alert.buttons["OK"].tap()
        XCTAssertFalse(alert.waitForExistence(timeout: 17), "OK did not end the search")
        shoot("lost-5-ok")
        launch()
        XCTAssertFalse(alert.waitForExistence(timeout: 20), "a launch raised the alert")
    }

    // testLostUnderSheet fails a search while each kind of sheet is open, and
    // checks the alert waits for the sheet to close, never shows once a place
    // was picked, and never blocks the next one.
    func testLostUnderSheet() {
        launch()
        tap("Use my location")
        answer("Allow While Using App")
        see(Self.lostTitle, within: 40)
        chooseEugene()
        gone(Self.lostTitle)
        let alert = app.alerts[Self.lostTitle]

        tap("My location")
        openSettings()
        XCTAssertFalse(alert.waitForExistence(timeout: 18), "the alert came over Settings")
        shoot("sheet-1-settings")
        tap("Done")
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "the alert was lost under Settings")
        shoot("sheet-2-after-settings")
        alert.buttons["OK"].tap()

        app.swipeUp()
        app.swipeDown()
        let tile = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'rain' OR label CONTAINS[c] 'window'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 20), "no flight plan tile")
        tap("My location")
        tile.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5), "no tile sheet")
        XCTAssertFalse(alert.waitForExistence(timeout: 18), "the alert came over the tile's sheet")
        tap("Done")
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "the alert was lost under the tile's sheet")
        alert.buttons["OK"].tap()

        tap("My location")
        app.buttons.matching(identifier: "magnifyingglass").firstMatch.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Eugene")
        XCTAssertFalse(alert.waitForExistence(timeout: 18), "the alert came over the search")
        XCTAssertEqual(field.value as? String, "Eugene", "the search lost its words")
        shoot("sheet-3-search")
        // The page behind the search has a chip that says Eugene alone.
        let found = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Eugene,'")).firstMatch
        for _ in 0..<4 where !(found.exists && found.isHittable) {
            field.typeText(XCUIKeyboardKey.delete.rawValue)
            field.typeText("e")
            _ = found.waitForExistence(timeout: 5)
        }
        found.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), "the search stayed open")
        XCTAssertFalse(alert.waitForExistence(timeout: 5), "the alert showed after a place was picked")

        tap("My location")
        XCTAssertTrue(alert.waitForExistence(timeout: 30), "an earlier alert blocked the next one")
        alert.buttons["OK"].tap()

        launch(["-skua.layouts.v5", Self.plansLayout])
        XCTAssertTrue(app.buttons["Add plan"].waitForExistence(timeout: 30), "no Plans card")
        tap("My location")
        app.swipeUp()
        tap("Add plan")
        let name = app.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "no new plan sheet")
        name.tap()
        name.typeText("Dawn run")
        XCTAssertFalse(alert.waitForExistence(timeout: 18), "the alert came over the new plan")
        XCTAssertEqual(name.value as? String, "Dawn run", "the new plan lost its words")
        shoot("sheet-4-plan")
        tap("Cancel")
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "the alert was lost under the new plan")
    }

    // chooseEugene picks Eugene in the place search from the place card.
    private func chooseEugene() {
        tap("Choose a place")
        pickEugene()
    }

    // pickEugene picks Eugene in the open place search.
    private func pickEugene() {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Eugene")
        let found = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Eugene'")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 30), "no search result")
        found.tap()
    }

    // launch starts the app fresh with more arguments.
    private func launch(_ arguments: [String] = []) {
        app.terminate()
        app.launchArguments = arguments
        app.launch()
    }

    // see waits for words on screen.
    private func see(_ words: String, within seconds: TimeInterval = 20) {
        XCTAssertTrue(app.staticTexts[words].waitForExistence(timeout: seconds), "never saw: \(words)")
    }

    // dontSee checks words are not on screen now.
    private func dontSee(_ words: String) {
        XCTAssertFalse(app.staticTexts[words].exists, "should not show: \(words)")
    }

    // gone waits for words to leave the screen.
    private func gone(_ words: String) {
        XCTAssertTrue(app.staticTexts[words].waitForNonExistence(timeout: 30), "still shows: \(words)")
    }

    // noQuestion checks the system is asking nothing.
    private func noQuestion() {
        XCTAssertFalse(springboard.alerts.firstMatch.waitForExistence(timeout: 2), "the system asked something")
    }

    // answer taps a button on the system's question until the question goes,
    // since a tap while it is still sliding in is lost.
    private func answer(_ label: String) {
        let button = springboard.alerts.buttons[label]
        XCTAssertTrue(button.waitForExistence(timeout: 20), "no question with \(label)")
        for _ in 0..<5 where button.exists {
            button.tap()
            if button.waitForNonExistence(timeout: 6) { return }
        }
        XCTAssertFalse(button.exists, "the question would not close")
    }

    // tap taps a button by name.
    private func tap(_ label: String) {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20), "no button: \(label)")
        button.tap()
    }

    // tab switches to a page.
    private func tab(_ name: String) {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.tap()
    }

    // reach scrolls the page until a button can be tapped above the tab bar.
    private func reach(_ label: String, within seconds: TimeInterval = 30) {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: seconds), "no button: \(label)")
        for _ in 0..<20 where button.frame.maxY > app.frame.height - 90 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
    }

    // openSettings opens the Settings sheet from the page's menu.
    private func openSettings() {
        app.buttons.matching(NSPredicate(format: "label IN {'More', 'ellipsis'}")).firstMatch.tap()
        tap("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
    }

    // switchValue reads a switch, "1" for On.
    private func switchValue(_ label: String) -> String? {
        app.switches.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch.value as? String
    }

    // flip taps a switch on its knob.
    private func flip(_ label: String) {
        app.switches.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    // shoot saves the screen to the folder walk.sh names.
    private func shoot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.7)
        guard let dir = ProcessInfo.processInfo.environment["SKUA_WALK_DIR"], !dir.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(
            to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }
}
