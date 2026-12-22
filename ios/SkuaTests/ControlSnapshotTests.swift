import XCTest

@testable import Skua

// ControlSnapshotTests checks what the Control Center weather button shows.
final class ControlSnapshotTests: XCTestCase {
    private let now = WatchFixture.now

    override func setUp() {
        PlaceClock.zone = TimeZone(identifier: "UTC")!
    }

    // testMakeReadsTheMoment checks the snapshot carries the temperature in
    // the chosen units and the sky in words.
    func testMakeReadsTheMoment() {
        let fc = WatchFixture.forecast(current: WatchFixture.current(tempC: 20, condition: "Partly Cloudy"))
        let us = ControlSnapshot.make(fc, place: "Austin", imperial: true, now: now)
        XCTAssertEqual(us.temp, "68°")
        XCTAssertEqual(us.condition, "Partly Cloudy")
        XCTAssertEqual(us.place, "Austin")
        XCTAssertFalse(us.symbol.isEmpty)
        XCTAssertEqual(ControlSnapshot.make(fc, place: "Austin", imperial: false, now: now).temp, "20°")
    }

    // testLabelWhileFresh checks a fresh snapshot shows its temperature and
    // place over the sky.
    func testLabelWhileFresh() {
        let snap = ControlSnapshot(place: "Austin", temp: "68°", condition: "Clear", symbol: "sun.max.fill", time: now)
        let l = ControlSnapshot.label(snap, now: now.addingTimeInterval(3600))
        XCTAssertEqual(l, ControlSnapshot.Label(title: "68° Austin", subtitle: "Clear", symbol: "sun.max.fill"))
    }

    // testLabelWhenOldOrMissing checks an old, future, or missing snapshot
    // shows a plain way into the app instead of a stale temperature.
    func testLabelWhenOldOrMissing() {
        let snap = ControlSnapshot(place: "Austin", temp: "68°", condition: "Clear", symbol: "sun.max.fill", time: now)
        let plain = ControlSnapshot.Label(title: "Skua", subtitle: "Tap to update", symbol: "cloud.sun.fill")
        XCTAssertEqual(ControlSnapshot.label(snap, now: now.addingTimeInterval(3 * 3600)), plain)
        XCTAssertEqual(ControlSnapshot.label(snap, now: now.addingTimeInterval(-3600)), plain)
        XCTAssertEqual(ControlSnapshot.label(nil, now: now), plain)
    }

    // testSnapshotRoundTrips checks the stored form reads back.
    func testSnapshotRoundTrips() throws {
        let snap = ControlSnapshot(place: "Saint-Malo", temp: "9°", condition: "Rain", symbol: "cloud.rain.fill", time: now)
        let back = try JSONDecoder().decode(ControlSnapshot.self, from: JSONEncoder().encode(snap))
        XCTAssertEqual(back, snap)
    }
}
