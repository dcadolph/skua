import XCTest

// ShotTests drives Skua through its App Store screenshots on a recorded day,
// Miami unless the runner names another. Run it through shoot.sh, which
// installs the recording into the app first and tells the runner where to
// save the pictures and which place to show.
final class ShotTests: XCTestCase {
    // place is the recorded place: SKUA_SHOT_FIXTURE, SKUA_SHOT_LAT,
    // SKUA_SHOT_LON, and SKUA_SHOT_NAME from the runner, else Miami.
    private static let place: (fixture: String, lat: String, lon: String, name: String) = {
        let env = ProcessInfo.processInfo.environment
        func value(_ key: String, _ fallback: String) -> String {
            guard let v = env[key], !v.isEmpty else { return fallback }
            return v
        }
        return (value("SKUA_SHOT_FIXTURE", "miami"), value("SKUA_SHOT_LAT", "25.76"),
                value("SKUA_SHOT_LON", "-80.19"), value("SKUA_SHOT_NAME", "Miami"))
    }()

    // launchArguments replay the recording at the moment it was made, placed
    // where it was made, with the debug permission prompts held back. With
    // SKUA_SHOT_SHIFT the replay moves by that many seconds, which the
    // runner's time zone cancels, so clock times read as recorded. The
    // longitude is quoted because the defaults system drops a bare value that
    // starts with a minus sign. The layout key comes from SKUA_SHOT_LAYOUT, a
    // saved layout file as a hex property list such as <7b22...>, to shoot
    // other cards. Unset, it is a plain string no saved layout decodes from,
    // so the shoot shows the default layout a new install gets.
    private static let launchArguments: [String] = {
        let env = ProcessInfo.processInfo.environment
        var args = [
            "-SkuaQuiet",
            "-skua.layouts.v5", env["SKUA_SHOT_LAYOUT"] ?? "default",
            "-SkuaShotFixture", place.fixture,
            "-SkuaFixtureReplay",
            "-SkuaShotLat", place.lat,
            "-SkuaShotLon", "\"\(place.lon)\"",
            "-SkuaShotName", place.name,
        ]
        if let shift = env["SKUA_SHOT_SHIFT"], !shift.isEmpty {
            args += ["-SkuaFixtureShift", shift]
        }
        return args
    }()

    // maxScrolls caps how far down the forecast the shoot pages.
    private static let maxScrolls = 8

    private var app: XCUIApplication!
    private var outDir: URL?
    private var last: Data?

    override func setUpWithError() throws {
        continueAfterFailure = false
        if let dir = ProcessInfo.processInfo.environment["SKUA_SHOT_DIR"], !dir.isEmpty {
            outDir = URL(fileURLWithPath: dir, isDirectory: true)
            try FileManager.default.createDirectory(at: outDir!, withIntermediateDirectories: true)
        }
        app = XCUIApplication()
        app.launchArguments = Self.launchArguments
        app.launchEnvironment["TZ"] = ProcessInfo.processInfo.environment["SKUA_SHOT_TZ"] ?? "America/New_York"
    }

    // testShoot captures the forecast top to bottom, the radar, and the
    // skua's own page.
    func testShoot() throws {
        app.launch()
        dismissPrompts()
        XCTAssertTrue(app.staticTexts[Self.place.name].firstMatch.waitForExistence(timeout: 30),
                      "\(Self.place.name) never appeared, so the recording did not load")
        settle(4)
        dismissPrompts()

        shoot("01-forecast")
        for i in 1...Self.maxScrolls {
            page()
            settle(1.5)
            if !shoot(String(format: "%02d-forecast-%d", i + 1, i)) { break }
        }

        tab("Radar")
        settle(6)
        shoot("20-radar")

        tab("Skua")
        settle(2)
        shoot("30-skua")
        page()
        settle(1.5)
        shoot("31-skua-2")
    }

    // dismissPrompts taps Allow on any system permission alert in front of
    // the app. Springboard owns those alerts, not the app. An alert with no
    // plain Allow, such as a calendar prompt left by an earlier test run, is
    // declined, since the shoot shows the fixture's calendar and never a real
    // one.
    private func dismissPrompts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let labels = ["Allow", "Allow While Using App", "OK", "Don’t Allow"]
        for _ in 0..<4 {
            let alert = springboard.alerts.firstMatch
            guard alert.waitForExistence(timeout: 3) else { return }
            guard let button = labels.lazy.map({ alert.buttons[$0] }).first(where: { $0.exists }) else {
                XCTFail("A system alert has no button the shoot knows: \(alert.label)")
                return
            }
            button.tap()
        }
    }

    // tab switches to the named tab with its button in the bottom bar.
    private func tab(_ name: String) {
        let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "No \(name) tab button")
        button.tap()
    }

    // page drags the content up by half a screen with no fling, so each shot
    // lands where the drag stopped.
    private func page() {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    // settle waits for animations and loads to finish.
    private func settle(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    // shoot saves the screen under name and attaches it to the result. It
    // reports false, saving nothing, when the screen matches the last shot,
    // which means a scroll reached the bottom.
    @discardableResult
    private func shoot(_ name: String) -> Bool {
        let shot = XCUIScreen.main.screenshot()
        let png = shot.pngRepresentation
        if png == last { return false }
        last = png
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let outDir {
            XCTAssertNoThrow(try png.write(to: outDir.appendingPathComponent(name + ".png")))
        }
        return true
    }
}
