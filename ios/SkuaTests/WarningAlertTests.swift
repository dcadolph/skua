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
    private func context(minutes: Double, shown: SyncPlace?, alerts: Bool = true, rain: Bool = true) -> PhoneContext {
        let s = SyncSettings(imperial: true, severeAlerts: alerts, rainAlerts: rain, changedAt: now)
        return PhoneContext(settings: s, shown: shown, places: [], sentAt: now.addingTimeInterval(-minutes * 60))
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
        XCTAssertFalse(defers(context(minutes: 10, shown: here, alerts: false), at: here))
        XCTAssertFalse(defers(nil, at: here))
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
    }
}
