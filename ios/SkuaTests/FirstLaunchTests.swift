import CoreLocation
import XCTest

@testable import Skua

// FakePosition is a location service the tests drive.
@MainActor
private final class FakePosition: PositionSource {
    var permission: Permission
    var recent: CLLocationCoordinate2D?
    var onPermission: (() -> Void)?
    var onPosition: ((CLLocationCoordinate2D?) -> Void)?
    // asks counts the times the system's question was raised.
    private(set) var asks = 0
    // locates counts the positions requested.
    private(set) var locates = 0

    init(_ permission: Permission) { self.permission = permission }

    func ask() { asks += 1 }
    func locate() { locates += 1 }

    // answer gives the system's answer.
    func answer(_ p: Permission) {
        permission = p
        onPermission?()
    }
}

// FirstLaunchTests checks Skua asks for one thing at a time and respects a no.
@MainActor
final class FirstLaunchTests: XCTestCase {
    private let here = CLLocationCoordinate2D(latitude: 44.05, longitude: -123.09)

    // facts is a fresh install, changed by edit.
    private func facts(_ edit: (inout AskFacts) -> Void = { _ in }) -> AskFacts {
        var f = AskFacts(hasPlace: false, hasForecast: false, location: .notAsked, finding: .idle, alerts: .notAsked,
                         calendar: .notAsked, alertsSkipped: false, calendarSkipped: false)
        edit(&f)
        return f
    }

    // shown is an install with a place and its forecast on screen.
    private func shown(_ edit: (inout AskFacts) -> Void = { _ in }) -> AskFacts {
        facts {
            $0.hasPlace = true
            $0.hasForecast = true
            $0.location = .allowed
            edit(&$0)
        }
    }

    // testAsks checks every step's one ask.
    func testAsks() {
        let cases: [(String, AskFacts, Ask?)] = [
            ("fresh install", facts(), .place(.ask)),
            ("fresh install, alerts not read", facts { $0.alerts = nil }, .place(.ask)),
            ("location refused, no place", facts { $0.location = .refused }, .place(.off)),
            ("allowed, looking", facts { $0.location = .allowed; $0.finding = .looking }, nil),
            ("allowed, lost", facts { $0.location = .allowed; $0.finding = .lost }, .place(.lost)),
            ("place found, no forecast yet", shown { $0.hasForecast = false }, nil),
            ("forecast shown, alerts not read", shown { $0.alerts = nil }, nil),
            ("forecast shown", shown(), .alerts),
            ("alerts allowed", shown { $0.alerts = .allowed }, .calendar),
            ("alerts refused", shown { $0.alerts = .refused }, .calendar),
            ("alerts skipped", shown { $0.alertsSkipped = true }, .calendar),
            ("calendar allowed", shown { $0.alerts = .allowed; $0.calendar = .allowed }, nil),
            ("calendar refused", shown { $0.alerts = .refused; $0.calendar = .refused }, nil),
            ("both skipped", shown { $0.alertsSkipped = true; $0.calendarSkipped = true }, nil),
            ("location refused, place chosen", shown { $0.location = .refused }, .calendar),
            ("place chosen, location never asked", shown { $0.location = .notAsked }, .calendar),
            ("a place, then lost", shown { $0.finding = .lost; $0.alerts = .allowed; $0.calendar = .allowed }, nil),
        ]
        for (name, f, want) in cases { XCTAssertEqual(f.ask, want, name) }
    }

    // testLaunchAsksNothing checks starting up never raises the system's
    // question, and a tap does.
    func testLaunchAsksNothing() {
        let source = FakePosition(.notAsked)
        let p = LocationProvider(source: source)
        p.start(hasPlace: false)
        XCTAssertEqual(source.asks, 0)
        XCTAssertEqual(source.locates, 0)
        p.requestQuietly()
        XCTAssertEqual(source.asks, 0)
        p.request(hasPlace: false)
        XCTAssertEqual(source.asks, 1)
        XCTAssertEqual(source.locates, 0)
        source.answer(.allowed)
        XCTAssertEqual(source.locates, 1)
        XCTAssertTrue(p.isLooking)
        source.onPosition?(here)
        XCTAssertEqual(p.fix?.latitude, here.latitude)
        XCTAssertEqual(p.finding, .idle)
    }

    // testRefused checks a no is shown, and a later tap on My location says so.
    func testRefused() {
        let source = FakePosition(.notAsked)
        let p = LocationProvider(source: source)
        p.start(hasPlace: false)
        p.request(hasPlace: false)
        source.answer(.refused)
        XCTAssertEqual(p.permission, .refused)
        XCTAssertFalse(p.offShown)
        p.requestQuietly()
        XCTAssertFalse(p.offShown)
        p.request(hasPlace: false)
        XCTAssertTrue(p.offShown)
        XCTAssertEqual(source.asks, 1)
        // Location turned on later in Settings, with still no place.
        source.answer(.allowed)
        XCTAssertEqual(source.locates, 1)
    }

    // testLatePosition checks no position in time says so, and one that comes
    // later still wins.
    func testLatePosition() async {
        let source = FakePosition(.allowed)
        let p = LocationProvider(source: source, patience: .milliseconds(50))
        p.start(hasPlace: false)
        XCTAssertEqual(p.finding, .looking)
        for _ in 0..<200 where p.finding != .lost { try? await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(p.finding, .lost)
        XCTAssertNil(p.fix)
        source.onPosition?(here)
        XCTAssertEqual(p.finding, .idle)
        XCTAssertEqual(p.fix?.latitude, here.latitude)
    }

    // testLateAfterChoice checks a position that arrives after a place was
    // picked changes nothing.
    func testLateAfterChoice() {
        let source = FakePosition(.allowed)
        let p = LocationProvider(source: source)
        p.start(hasPlace: false)
        p.placeChosen()
        source.onPosition?(here)
        XCTAssertNil(p.fix)
        XCTAssertEqual(p.finding, .idle)
    }

    // testFailure checks a failed request says so at once, and trying again
    // looks again.
    func testFailure() {
        let source = FakePosition(.allowed)
        let p = LocationProvider(source: source)
        p.start(hasPlace: false)
        source.onPosition?(nil)
        XCTAssertEqual(p.finding, .lost)
        p.request(hasPlace: false)
        XCTAssertEqual(p.finding, .looking)
        XCTAssertEqual(source.locates, 2)
    }

    // tapped is a search the person tapped for with a place on screen.
    private func tapped(_ source: FakePosition, patience: Duration = .seconds(15)) -> LocationProvider {
        let p = LocationProvider(source: source, patience: patience, beat: .milliseconds(20))
        p.request(hasPlace: true)
        return p
    }

    // lost waits for a search to end with nothing.
    private func lost(_ p: LocationProvider) async {
        for _ in 0..<200 where p.finding != .lost { try? await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(p.finding, .lost)
    }

    // testTappedNoPosition checks a tapped search that runs out of time says so
    // and moves nothing, and trying again can say so again.
    func testTappedNoPosition() async {
        let p = tapped(FakePosition(.allowed), patience: .milliseconds(50))
        XCTAssertTrue(p.isSeeking)
        XCTAssertFalse(p.lostShown)
        await lost(p)
        XCTAssertTrue(p.lostShown)
        XCTAssertFalse(p.isSeeking)
        XCTAssertNil(p.fix)
        p.lostShown = false
        p.request(hasPlace: true)
        XCTAssertTrue(p.isSeeking)
        await lost(p)
        XCTAssertTrue(p.lostShown)
    }

    // testTappedFailure checks a tapped search whose request fails says so
    // without waiting out the time.
    func testTappedFailure() async {
        let source = FakePosition(.allowed)
        let p = tapped(source)
        source.onPosition?(nil)
        await lost(p)
        XCTAssertTrue(p.lostShown)
        XCTAssertNil(p.fix)
    }

    // testTappedFirstAsk checks a tap that first raises the system's question
    // still says so when the search after a yes finds nothing.
    func testTappedFirstAsk() async {
        let source = FakePosition(.notAsked)
        let p = tapped(source)
        XCTAssertFalse(p.isSeeking)
        source.answer(.allowed)
        XCTAssertTrue(p.isSeeking)
        source.onPosition?(nil)
        await lost(p)
        XCTAssertTrue(p.lostShown)
    }

    // testUntappedQuiet checks a search from launch or a widget link fails
    // quietly with a place on screen, and a tap with no place leaves it to the
    // card.
    func testUntappedQuiet() async {
        let searches: [(String, (LocationProvider) -> Void)] = [
            ("launch", { $0.start(hasPlace: true) }),
            ("widget link", { $0.requestQuietly() }),
            ("tap with no place", { $0.request(hasPlace: false) }),
        ]
        for (name, search) in searches {
            let source = FakePosition(.allowed)
            let failed = LocationProvider(source: source)
            search(failed)
            XCTAssertFalse(failed.isSeeking, name)
            source.onPosition?(nil)
            XCTAssertEqual(failed.finding, .lost, name)
            XCTAssertFalse(failed.lostShown, name)
            let late = LocationProvider(source: FakePosition(.allowed), patience: .milliseconds(50))
            search(late)
            await lost(late)
            XCTAssertFalse(late.lostShown, name)
        }
    }

    // testLateAgainstAlert checks a position that comes while the alert is up
    // wins and closes it, and one that comes after OK changes nothing.
    func testLateAgainstAlert() async {
        for ok in [false, true] {
            let source = FakePosition(.allowed)
            let p = tapped(source)
            source.onPosition?(nil)
            await lost(p)
            XCTAssertTrue(p.lostShown)
            if ok { p.placeChosen() }
            source.onPosition?(here)
            XCTAssertFalse(p.lostShown)
            XCTAssertEqual(p.fix?.latitude, ok ? nil : here.latitude)
            XCTAssertEqual(p.finding, .idle)
        }
    }

    // testPickedDuringSearch checks picking a place cancels a tapped search, so
    // no alert follows and a late position is ignored.
    func testPickedDuringSearch() async {
        let source = FakePosition(.allowed)
        let p = tapped(source, patience: .milliseconds(50))
        p.placeChosen()
        XCTAssertFalse(p.isSeeking)
        source.onPosition?(nil)
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(p.lostShown)
        XCTAssertEqual(p.finding, .idle)
        source.onPosition?(here)
        XCTAssertNil(p.fix)
    }

    // testAlertWaitsForSheets checks an alert raised under an open sheet shows
    // once the last one closes, and not if a place was picked, a position came,
    // or location was turned on meanwhile.
    func testAlertWaitsForSheets() async {
        let (first, second) = (UUID(), UUID())
        for ending in ["nothing", "picked", "found", "retried"] {
            let source = FakePosition(.allowed)
            let p = tapped(source)
            let sheets = OpenSheets()
            sheets.add(first)
            sheets.add(second)
            source.onPosition?(nil)
            await lost(p)
            XCTAssertTrue(p.lostShown, ending)
            XCTAssertFalse(sheets.shows(p.lostShown), ending)
            switch ending {
            case "picked": p.placeChosen()
            case "found": source.onPosition?(here)
            case "retried": p.request(hasPlace: true)
            default: break
            }
            sheets.remove(first)
            XCTAssertFalse(sheets.shows(p.lostShown), ending)
            sheets.remove(second)
            XCTAssertEqual(sheets.shows(p.lostShown), ending == "nothing", ending)
        }
        for allowed in [false, true] {
            let source = FakePosition(.refused)
            let p = tapped(source)
            let sheets = OpenSheets()
            sheets.add(first)
            XCTAssertTrue(p.offShown)
            XCTAssertFalse(sheets.shows(p.offShown))
            if allowed { source.answer(.allowed) } else { p.placeChosen() }
            XCTAssertFalse(p.offShown)
            p.request(hasPlace: true)
            sheets.remove(first)
            XCTAssertEqual(sheets.shows(p.offShown), !allowed)
        }
    }

    // testCountdownSwitch checks the Rain countdown reads On only when nothing
    // blocks it, names the location first, and keeps the stored setting.
    func testCountdownSwitch() {
        let cases: [(stored: Bool, location: Permission, activities: Bool, shown: Bool, block: CountdownSwitch.Block?)] = [
            (true, .allowed, true, true, nil),
            (false, .allowed, true, false, nil),
            (true, .refused, true, false, .location),
            (true, .notAsked, true, false, .location),
            (true, .allowed, false, false, .activities),
            (true, .refused, false, false, .location),
        ]
        for c in cases {
            let s = CountdownSwitch(stored: c.stored, location: c.location, activities: c.activities)
            XCTAssertEqual(s.shown, c.shown, "\(c)")
            XCTAssertEqual(s.block, c.block, "\(c)")
            XCTAssertEqual(s.stored, c.stored, "\(c)")
        }
    }

    // testSwitches checks a switch shows On only when the setting and the
    // system agree.
    func testSwitches() {
        XCTAssertTrue(AlertSwitch.shown(stored: true, needs: [.allowed]))
        XCTAssertTrue(AlertSwitch.shown(stored: true, needs: [.allowed, .allowed]))
        XCTAssertFalse(AlertSwitch.shown(stored: false, needs: [.allowed]))
        XCTAssertFalse(AlertSwitch.shown(stored: true, needs: [.refused]))
        XCTAssertFalse(AlertSwitch.shown(stored: true, needs: [.notAsked]))
        XCTAssertFalse(AlertSwitch.shown(stored: true, needs: [nil]))
        XCTAssertFalse(AlertSwitch.shown(stored: true, needs: [.allowed, .refused]))
    }

    // testAlertsAccess checks reading the answer never asks.
    func testAlertsAccess() async {
        var asks = 0
        let a = AlertsAccess(read: { .notAsked }, prompt: { asks += 1; return .refused })
        XCTAssertNil(a.permission)
        await a.refresh()
        XCTAssertEqual(a.permission, .notAsked)
        XCTAssertEqual(asks, 0)
        await a.ask()
        XCTAssertEqual(a.permission, .refused)
        XCTAssertEqual(asks, 1)
    }

    // testNoPlace checks no place means no alert check, and a widget or
    // control with no place shows its words and no number.
    func testNoPlace() {
        XCTAssertNil(WidgetPlaces.watched(fix: nil, last: nil))
        XCTAssertNil(WidgetPlaces.resolve(.here, live: nil, fix: nil, last: nil))
        let label = ControlSnapshot.label(nil, now: Date(), hasPlace: false)
        XCTAssertEqual(label.title, "Open Skua")
        XCTAssertEqual(label.subtitle, "to choose a place")
    }
}
