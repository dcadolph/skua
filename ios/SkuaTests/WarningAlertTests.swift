import XCTest

@testable import Skua

// WarningAlertTests covers which device posts an official warning, and that the
// person is told once.
final class WarningAlertTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let here = SyncPlace(name: "Austin", lat: 30.27, lon: -97.74, zone: nil, isFix: true)
    private let away = SyncPlace(name: "Miami", lat: 25.76, lon: -80.19, zone: nil, isFix: false)

    // warning is a warning of some severity, ending in an hour unless told.
    private func warning(_ event: String, _ severity: String = "Severe", ends: TimeInterval = 3600) -> WeatherAlert {
        WeatherAlert(event: event, headline: event + " issued", severity: severity, urgency: "", area: "Travis, TX",
                     onset: now, ends: now.addingTimeInterval(ends), description: "", instruction: "")
    }

    // context is the phone's word some minutes ago.
    private func context(minutes: Double, shown: SyncPlace?, alerts: Bool = true, rain: Bool = true,
                         mayPost: Bool? = nil, checked: Double? = nil) -> PhoneContext {
        let s = SyncSettings(imperial: true, severeAlerts: alerts, rainAlerts: rain, changedAt: now)
        return PhoneContext(settings: s, shown: shown, places: [], sentAt: now.addingTimeInterval(-minutes * 60),
                            mayPost: mayPost,
                            checked: WarningCheck(lat: here.lat, lon: here.lon, at: now.addingTimeInterval(-(checked ?? minutes) * 60)))
    }

    // testWatchDefersOnlyToANearFreshPhone checks when the phone can be counted
    // on, and that the rain switch has no say.
    func testWatchDefersOnlyToANearFreshPhone() {
        func defers(_ c: PhoneContext?, at place: SyncPlace) -> Bool {
            WatchSync.watchDefersWarnings(context: c, watchPlace: place, now: now)
        }
        XCTAssertTrue(defers(context(minutes: 10, shown: here), at: here))
        XCTAssertTrue(defers(context(minutes: 10, shown: here, rain: false), at: here))
        XCTAssertFalse(WatchSync.watchDefers(context: context(minutes: 10, shown: here, rain: false), watchPlace: here, now: now))
        XCTAssertTrue(defers(context(minutes: 39, shown: here), at: here))
        XCTAssertFalse(defers(context(minutes: 41, shown: here), at: here))
        XCTAssertFalse(defers(context(minutes: 10, shown: here), at: away))
        XCTAssertFalse(defers(context(minutes: 10, shown: away), at: away), "the phone is only looking at it")
        XCTAssertTrue(defers(context(minutes: 10, shown: away), at: here), "it still checks where it is")
        XCTAssertFalse(defers(context(minutes: 1, shown: here, checked: 41), at: here), "a forecast is not a check")
        var never = context(minutes: 1, shown: here)
        never.checked = nil
        XCTAssertFalse(defers(never, at: here), "its check failed")
        let mileOff = SyncPlace(name: "", lat: here.lat + 0.07, lon: here.lon, zone: nil, isFix: false)
        XCTAssertFalse(defers(context(minutes: 1, shown: here), at: mileOff), "a warning's area can end between them")
        XCTAssertTrue(WatchSync.watchDefers(context: context(minutes: 1, shown: here), watchPlace: mileOff, now: now))
        XCTAssertFalse(defers(context(minutes: 10, shown: here, alerts: false), at: here))
        XCTAssertFalse(defers(nil, at: here))
    }

    // testWhoPostsByThePhonesPermission checks the watch waits for a phone that
    // may post or does not say, and not for one that may not, for warnings and
    // for rain, and that the watch still needs its own switch and permission.
    func testWhoPostsByThePhonesPermission() {
        for (mayPost, waits) in [(true, true), (nil, true), (false, false)] as [(Bool?, Bool)] {
            let c = context(minutes: 10, shown: here, mayPost: mayPost)
            let warnings = WatchSync.watchDefersWarnings(context: c, watchPlace: here, now: now)
            let rain = WatchSync.watchDefers(context: c, watchPlace: here, now: now)
            XCTAssertEqual(warnings, waits, "warnings, \(String(describing: mayPost))")
            XCTAssertEqual(rain, waits, "rain, \(String(describing: mayPost))")
            let plan = RainAlert.Plan(fire: now.addingTimeInterval(900), start: now.addingTimeInterval(1800), title: "", body: "")
            for enabled in [true, false] {
                let due = WarningAlert.due([warning("Tornado Warning")], enabled: enabled, defers: warnings, seen: [], now: now)
                XCTAssertEqual(due.isEmpty, waits || !enabled)
                let step = RainAlert.decide(plan: plan, enabled: enabled, defers: rain, lastStart: nil, lastFire: nil, peer: nil, now: now)
                XCTAssertEqual(step, waits || !enabled ? .withdraw : .schedule(plan))
            }
        }
    }

    // testRainIsNeverLeftToNobody checks a rain has one device to post it when
    // the phone's permission changes with the rain already claimed.
    func testRainIsNeverLeftToNobody() {
        let plan = RainAlert.Plan(fire: now.addingTimeInterval(900), start: now.addingTimeInterval(1800), title: "", body: "")
        let refused = context(minutes: 0, shown: here, mayPost: false)
        func claim(_ by: String, fires: TimeInterval) -> RainClaim {
            RainClaim(start: plan.start, fire: now.addingTimeInterval(fires), by: by)
        }
        XCTAssertFalse(WatchSync.holds(claim("phone", fires: 900), context: refused), "it will never show")
        XCTAssertTrue(WatchSync.holds(claim("phone", fires: -60), context: refused), "it already showed")
        XCTAssertTrue(WatchSync.holds(claim("phone", fires: 900), context: context(minutes: 0, shown: here, mayPost: true)))
        XCTAssertTrue(WatchSync.holds(claim("phone", fires: 900), context: nil))
        // The watch claimed the rain, then the phone was allowed.
        let watch = RainAlert.decide(plan: plan, enabled: true, defers: true, lastStart: plan.start, lastFire: plan.fire, peer: nil, now: now)
        XCTAssertEqual(watch, .keep)
        let phone = RainAlert.decide(plan: plan, enabled: true, defers: false, lastStart: nil, lastFire: nil,
                                     peer: claim("watch", fires: 900), now: now)
        XCTAssertEqual(phone, .withdraw)
        let other = RainAlert.decide(plan: plan, enabled: true, defers: true, lastStart: now.addingTimeInterval(-7200),
                                     lastFire: now.addingTimeInterval(-8000), peer: nil, now: now)
        XCTAssertEqual(other, .withdraw)
    }

    // testDue checks what is posted: Severe and Extreme that stand, once each,
    // and nothing with the switch off, permission refused, or the phone on it.
    func testDue() {
        let all = [warning("Tornado Warning", "Extreme"), warning("Flood Warning"), warning("Flood Warning"),
                   warning("Wind Advisory", "Moderate"), warning("Storm Warning", ends: -1)]
        func due(enabled: Bool = true, defers: Bool = false, seen: [String] = []) -> [String] {
            WarningAlert.due(all, enabled: enabled, defers: defers, seen: seen, now: now).map(\.event)
        }
        XCTAssertEqual(due(), ["Tornado Warning", "Flood Warning"])
        XCTAssertEqual(due(enabled: false), [])
        XCTAssertEqual(due(defers: true), [])
        XCTAssertEqual(due(seen: [all[0].id]), ["Flood Warning"], "claimed before")
        XCTAssertEqual(due(seen: all.map(\.id)), [])
    }

    // testRemember checks the newest ids are the ones kept.
    func testRemember() {
        let old = (0..<WarningAlert.kept).map { "id \($0)" }
        let next = WarningAlert.remember(["new", "id 0"], in: old)
        XCTAssertEqual(next.count, WarningAlert.kept)
        XCTAssertEqual(next.suffix(2), ["new", "id 0"])
        XCTAssertFalse(next.contains("id 1"))
    }

    // testWarnsOnlyWhereThePersonIs checks a place someone is only looking at
    // is never posted for.
    func testWarnsOnlyWhereThePersonIs() {
        XCTAssertTrue(WatchSync.warnsFor(here, choice: .here, located: true))
        XCTAssertFalse(WatchSync.warnsFor(away, choice: .here, located: true), "a fix failed and the phone shows elsewhere")
        XCTAssertTrue(WatchSync.warnsFor(here, choice: .phone, located: true))
        XCTAssertFalse(WatchSync.warnsFor(away, choice: .phone, located: true))
        XCTAssertTrue(WatchSync.warnsFor(away, choice: .phone, located: false))
        XCTAssertFalse(WatchSync.warnsFor(away, choice: .saved(away), located: false))
    }

    // testWords checks the notification says what the phone's always has.
    func testWords() {
        let c = WarningAlert.content(warning("Tornado Warning"), place: "Austin")
        XCTAssertEqual(c.title, "Austin: Tornado Warning")
        XCTAssertEqual(c.body, "Tornado Warning issued")
        XCTAssertEqual(WarningAlert.content(warning("Tornado Warning"), place: "").title, "Your location: Tornado Warning")
    }

    // testClaimsCross checks a claim survives the trip, and a context from a
    // phone that sends no warnings still reads.
    func testClaimsCross() {
        let claim = WarningClaim(ids: [warning("Tornado Warning").id])
        XCTAssertEqual(WatchSync.unpack(WarningClaim.self, from: WatchSync.pack(claim, as: WatchSync.warningKey),
                                        key: WatchSync.warningKey), claim)
        let old = WatchSync.unpack(PhoneContext.self, from: WatchSync.pack(context(minutes: 1, shown: here), as: WatchSync.contextKey),
                                   key: WatchSync.contextKey)
        XCTAssertNotNil(old)
        XCTAssertNil(old?.warned)
        XCTAssertNil(old?.mayPost)
        let refused = WatchSync.pack(context(minutes: 1, shown: here, mayPost: false), as: WatchSync.contextKey)
        XCTAssertEqual(WatchSync.unpack(PhoneContext.self, from: refused, key: WatchSync.contextKey)?.mayPost, false)
    }
}
