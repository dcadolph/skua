import XCTest

@testable import Skua

// WatchSyncTests checks the Smart Stack moments, the phone and watch sync
// payloads and rules, the rain alert dedupe, and the rain chip.
final class WatchSyncTests: XCTestCase {
    private let now = WatchFixture.now

    override func setUp() {
        PlaceClock.zone = TimeZone(identifier: "UTC")!
    }

    // minutes builds an hour of minutes wet from start to stop.
    private func minutes(from start: Int, to stop: Int, rate: Double = 1.5) -> [MinutePoint] {
        (0..<61).map { i in
            MinutePoint(time: now.addingTimeInterval(Double(i) * 60), mmPerHour: i >= start && i < stop ? rate : 0,
                        chance: i >= start && i < stop ? 1 : 0,
                        kind: i >= start && i < stop ? "rain" : "none")
        }
    }

    // testRainSoonMoment opens a quarter hour before rain and ends at its stop.
    func testRainSoonMoment() {
        let fc = WatchFixture.forecast(minutes: minutes(from: 25, to: 40))
        let w = WatchMoments.rainSoon(fc, now: now)
        XCTAssertEqual(w?.start, now.addingTimeInterval(10 * 60))
        XCTAssertEqual(w?.end, now.addingTimeInterval(40 * 60))
        XCTAssertNil(WatchMoments.rainSoon(WatchFixture.forecast(minutes: minutes(from: 0, to: 0)), now: now))
    }

    // testUVHighMoment covers today's hours in the high band.
    func testUVHighMoment() {
        let uvs: [Double] = [3, 5, 6, 8, 7, 5, 2, 0]
        let fc = WatchFixture.forecast(hourly: uvs.enumerated().map { WatchFixture.hour($0.offset, uv: $0.element) })
        let w = WatchMoments.uvHigh(fc, now: now)
        XCTAssertEqual(w?.start, now.addingTimeInterval(2 * 3600))
        XCTAssertEqual(w?.end, now.addingTimeInterval(5 * 3600))
        let low = WatchFixture.forecast(hourly: (0..<8).map { WatchFixture.hour($0, uv: 4) })
        XCTAssertNil(WatchMoments.uvHigh(low, now: now))
    }

    // testSunsetSoonMoment is the hour before sunset.
    func testSunsetSoonMoment() {
        let fc = WatchFixture.forecast()
        let w = WatchMoments.sunsetSoon(fc, now: now)
        XCTAssertEqual(w?.start, now.addingTimeInterval(8 * 3600))
        XCTAssertEqual(w?.end, now.addingTimeInterval(9 * 3600))
        XCTAssertEqual(WatchMoments.sunsetSoon(fc, now: now.addingTimeInterval(8.5 * 3600))?.start,
                       now.addingTimeInterval(8.5 * 3600))
    }

    // testFreezeTonightMoment opens two hours before sunset and ends at the
    // first freezing hour, and stays shut without a night freeze.
    func testFreezeTonightMoment() {
        let temps: [Double] = [6, 6, 5, 5, 4, 4, 3, 3, 2, 2, 1, 1, 0.5, 0, -1, -2]
        let fc = WatchFixture.forecast(hourly: temps.enumerated().map { WatchFixture.hour($0.offset, tempC: $0.element) })
        let w = WatchMoments.freezeTonight(fc, now: now)
        XCTAssertEqual(w?.start, now.addingTimeInterval(7 * 3600))
        XCTAssertEqual(w?.end, now.addingTimeInterval(13 * 3600))
        let mild = WatchFixture.forecast(hourly: (0..<16).map { WatchFixture.hour($0, tempC: 3) })
        XCTAssertNil(WatchMoments.freezeTonight(mild, now: now))
        let frozen = WatchFixture.forecast(current: WatchFixture.current(tempC: -3))
        XCTAssertNil(WatchMoments.freezeTonight(frozen, now: now))
    }

    // testPayloadsRoundTrip checks every payload survives the trip.
    func testPayloadsRoundTrip() {
        let settings = SyncSettings(imperial: false, severeAlerts: true, rainAlerts: false, changedAt: now)
        let place = SyncPlace(name: "Glasgow", lat: 55.86, lon: -4.25, zone: "Europe/London", isFix: true)
        let ctx = PhoneContext(settings: settings, shown: place, places: [place], sentAt: now)
        let got = WatchSync.unpack(PhoneContext.self, from: WatchSync.pack(ctx, as: WatchSync.contextKey), key: WatchSync.contextKey)
        XCTAssertEqual(got?.settings, settings)
        XCTAssertEqual(got?.shown, place)
        XCTAssertEqual(got?.sentAt, now)
        let push = ForecastPush(forecast: WatchFixture.forecast(minutes: minutes(from: 10, to: 20)), place: place, fetchedAt: now)
        let back = WatchSync.unpack(ForecastPush.self, from: WatchSync.pack(push, as: WatchSync.forecastKey), key: WatchSync.forecastKey)
        XCTAssertEqual(back?.forecast.minutes?.count, 61)
        XCTAssertEqual(back?.forecast.current.time, now)
        let claim = RainClaim(start: now, fire: now, by: "phone")
        XCTAssertEqual(WatchSync.unpack(RainClaim.self, from: WatchSync.pack(claim, as: WatchSync.claimKey), key: WatchSync.claimKey), claim)
        XCTAssertNil(WatchSync.unpack(RainClaim.self, from: WatchSync.pack(claim, as: WatchSync.claimKey), key: WatchSync.settingsKey))
        let choice = WatchPlaceChoice.saved(place)
        XCTAssertEqual(try JSONDecoder().decode(WatchPlaceChoice.self, from: JSONEncoder().encode(choice)), choice)
    }

    // testTrimmedKeepsWhatTheWatchShows checks the push stays small.
    func testTrimmedKeepsWhatTheWatchShows() {
        let fc = WatchFixture.forecast(hourly: (-3..<48).map { WatchFixture.hour($0) })
        let t = WatchSync.trimmed(fc, now: now)
        XCTAssertEqual(t.hourly.count, 36)
        XCTAssertEqual(t.hourly.first?.time, now)
    }

    // testSettingsLaterEditWins checks the merge rule.
    func testSettingsLaterEditWins() {
        let phone = SyncSettings(imperial: true, severeAlerts: true, rainAlerts: true, changedAt: now)
        let watch = SyncSettings(imperial: false, severeAlerts: true, rainAlerts: true, changedAt: now.addingTimeInterval(60))
        XCTAssertEqual(WatchSync.newer(phone, watch), watch)
        XCTAssertEqual(WatchSync.newer(watch, phone), watch)
        XCTAssertEqual(WatchSync.newer(phone, phone), phone)
    }

    // testPaletteTravelsWithSettings checks that a palette picked on one side
    // reaches the other through the same later-edit rule and survives packing.
    func testPaletteTravelsWithSettings() {
        let phone = SyncSettings(imperial: true, severeAlerts: true, rainAlerts: true, palette: "storm", changedAt: now)
        let watch = SyncSettings(imperial: true, severeAlerts: true, rainAlerts: true, palette: "dusk",
                                 changedAt: now.addingTimeInterval(60))
        XCTAssertEqual(WatchSync.newer(phone, watch).palette, "dusk")
        let packed = WatchSync.pack(watch, as: WatchSync.settingsKey)
        XCTAssertEqual(WatchSync.unpack(SyncSettings.self, from: packed, key: WatchSync.settingsKey)?.palette, "dusk")
    }

    // testAcceptsPushForChosenPlace checks which pushes the watch takes.
    func testAcceptsPushForChosenPlace() {
        let fix = SyncPlace(name: "Here", lat: 55.86, lon: -4.25, zone: nil, isFix: true)
        let saved = SyncPlace(name: "Oban", lat: 56.41, lon: -5.47, zone: nil, isFix: false)
        XCTAssertTrue(WatchSync.accepts(fix, choice: .here))
        XCTAssertFalse(WatchSync.accepts(saved, choice: .here))
        XCTAssertTrue(WatchSync.accepts(saved, choice: .saved(saved)))
        XCTAssertFalse(WatchSync.accepts(fix, choice: .saved(saved)))
        XCTAssertTrue(WatchSync.accepts(saved, choice: .phone))
    }

    // testUrgentBudget checks when the phone spends an urgent push.
    func testUrgentBudget() {
        XCTAssertFalse(WatchSync.urgentAllowed(remaining: 50, complicationOn: false, lastUrgent: nil, rainChanged: true, now: now))
        XCTAssertFalse(WatchSync.urgentAllowed(remaining: 0, complicationOn: true, lastUrgent: nil, rainChanged: true, now: now))
        XCTAssertTrue(WatchSync.urgentAllowed(remaining: 50, complicationOn: true, lastUrgent: nil, rainChanged: false, now: now))
        XCTAssertFalse(WatchSync.urgentAllowed(remaining: 50, complicationOn: true, lastUrgent: now.addingTimeInterval(-600),
                                               rainChanged: false, now: now))
        XCTAssertTrue(WatchSync.urgentAllowed(remaining: 50, complicationOn: true, lastUrgent: now.addingTimeInterval(-1800),
                                              rainChanged: false, now: now))
        XCTAssertFalse(WatchSync.urgentAllowed(remaining: 6, complicationOn: true, lastUrgent: nil, rainChanged: false, now: now))
        XCTAssertTrue(WatchSync.urgentAllowed(remaining: 2, complicationOn: true, lastUrgent: now, rainChanged: true, now: now))
        let dry = WatchFixture.forecast(minutes: minutes(from: 0, to: 0))
        let wet = WatchFixture.forecast(minutes: minutes(from: 12, to: 30))
        XCTAssertEqual(WatchSync.rainKey(dry, now: now), "dry")
        XCTAssertNotEqual(WatchSync.rainKey(wet, now: now), WatchSync.rainKey(dry, now: now))
        XCTAssertEqual(WatchSync.rainKey(wet, now: now), WatchSync.rainKey(wet, now: now.addingTimeInterval(60)))
    }

    // testWatchDefersToFreshPhone checks which device owns the rain alert.
    func testWatchDefersToFreshPhone() {
        let on = SyncSettings(imperial: true, severeAlerts: true, rainAlerts: true, changedAt: now)
        let fix = SyncPlace(name: "Here", lat: 55.86, lon: -4.25, zone: nil, isFix: true)
        let fresh = PhoneContext(settings: on, shown: fix, places: [], sentAt: now.addingTimeInterval(-600))
        XCTAssertTrue(WatchSync.watchDefers(context: fresh, watchPlace: fix, now: now))
        let old = PhoneContext(settings: on, shown: fix, places: [], sentAt: now.addingTimeInterval(-3600))
        XCTAssertFalse(WatchSync.watchDefers(context: old, watchPlace: fix, now: now))
        let elsewhere = SyncPlace(name: "Tokyo", lat: 35.68, lon: 139.69, zone: nil, isFix: false)
        XCTAssertFalse(WatchSync.watchDefers(context: fresh, watchPlace: elsewhere, now: now))
        let saved = PhoneContext(settings: on, shown: elsewhere, places: [], sentAt: now)
        XCTAssertFalse(WatchSync.watchDefers(context: saved, watchPlace: elsewhere, now: now))
        var off = on
        off.rainAlerts = false
        XCTAssertFalse(WatchSync.watchDefers(context: PhoneContext(settings: off, shown: fix, places: [], sentAt: now),
                                             watchPlace: fix, now: now))
        XCTAssertFalse(WatchSync.watchDefers(context: nil, watchPlace: fix, now: now))
    }

    // testAlertDecisionDedupes checks one device posts each rain alert.
    func testAlertDecisionDedupes() {
        let fc = WatchFixture.forecast(minutes: minutes(from: 20, to: 40))
        let plan = RainAlert.plan(fc, now: now)
        XCTAssertNotNil(plan)
        XCTAssertEqual(RainAlert.decide(plan: plan, enabled: true, defers: false, lastStart: nil, lastFire: nil,
                                        peer: nil, now: now), .schedule(plan!))
        XCTAssertEqual(RainAlert.decide(plan: plan, enabled: false, defers: false, lastStart: nil, lastFire: nil,
                                        peer: nil, now: now), .withdraw)
        XCTAssertEqual(RainAlert.decide(plan: nil, enabled: true, defers: false, lastStart: nil, lastFire: nil,
                                        peer: nil, now: now), .withdraw)
        XCTAssertEqual(RainAlert.decide(plan: plan, enabled: true, defers: true, lastStart: nil, lastFire: nil,
                                        peer: nil, now: now), .withdraw)
        let peer = RainClaim(start: plan!.start.addingTimeInterval(4 * 60), fire: now, by: "phone")
        XCTAssertEqual(RainAlert.decide(plan: plan, enabled: true, defers: false, lastStart: nil, lastFire: nil,
                                        peer: peer, now: now), .withdraw)
        let otherRain = RainClaim(start: plan!.start.addingTimeInterval(-3 * 3600), fire: now.addingTimeInterval(-3 * 3600), by: "phone")
        XCTAssertEqual(RainAlert.decide(plan: plan, enabled: true, defers: false, lastStart: nil, lastFire: nil,
                                        peer: otherRain, now: now), .schedule(plan!))
        XCTAssertEqual(RainAlert.decide(plan: plan, enabled: true, defers: false, lastStart: plan!.start,
                                        lastFire: now.addingTimeInterval(-60), peer: nil, now: now), .keep)
        XCTAssertEqual(RainAlert.decide(plan: plan, enabled: true, defers: false, lastStart: plan!.start,
                                        lastFire: now.addingTimeInterval(600), peer: nil, now: now), .schedule(plan!))
    }

    // testRainChipReadsMinutes checks the chip reads the minute nowcast, so it
    // agrees with the watch, and falls back to the 15-minute series.
    func testRainChipReadsMinutes() {
        let wet = WatchFixture.forecast(minutes: minutes(from: 7, to: 30))
        XCTAssertEqual(RainCall.make(wet, now: now), "Rain ~7m")
        XCTAssertEqual(Nowcast.short(wet, now: now), "Rain in 7 min")
        let dry = WatchFixture.forecast(minutes: minutes(from: 0, to: 0))
        XCTAssertEqual(RainCall.make(dry, now: now), "Dry next 60m")
        let trace = WatchFixture.forecast(minutes: minutes(from: 3, to: 60, rate: 0.2))
        XCTAssertEqual(RainCall.make(trace, now: now), "Dry next 60m")
        let raining = WatchFixture.forecast(current: WatchFixture.current(condition: "Rain"), minutes: minutes(from: 0, to: 0))
        XCTAssertEqual(RainCall.make(raining, now: now), "Rain now")
        var fallback = WatchFixture.forecast()
        fallback.minutes = nil
        XCTAssertNil(RainCall.make(fallback, now: now))
    }

    // testReplayKeepsDayMarkers checks a replay moves moments by the same
    // amount, leaves each day's calendar marker where it was for a shift under
    // half a day, and moves it by whole days for a replay a day or more later.
    func testReplayKeepsDayMarkers() throws {
        let fc = WatchFixture.forecast()
        let data = try SkuaClient.encode(fc)
        let later = fc.current.time.addingTimeInterval(3600)
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let moved = try dec.decode(Forecast.self, from: FixtureReplay.shifted(Data(data.utf8), now: later))
        XCTAssertEqual(moved.current.time.timeIntervalSince(fc.current.time), 3600, accuracy: 1)
        XCTAssertEqual(moved.hourly[0].time.timeIntervalSince(fc.hourly[0].time), 3600, accuracy: 1)
        XCTAssertEqual(moved.daily[0].date.timeIntervalSince(fc.daily[0].date), 0, accuracy: 1)
        XCTAssertEqual(moved.daily[0].sunrise.timeIntervalSince(fc.daily[0].sunrise), 3600, accuracy: 1)
        let nextDay = fc.current.time.addingTimeInterval(26 * 3600)
        let day = try dec.decode(Forecast.self, from: FixtureReplay.shifted(Data(data.utf8), now: nextDay))
        XCTAssertEqual(day.daily[0].date.timeIntervalSince(fc.daily[0].date), 86_400, accuracy: 1)
        XCTAssertEqual(day.hourly[0].time.timeIntervalSince(fc.hourly[0].time), 26 * 3600, accuracy: 1)
    }

    // testReplaySetShift checks a set shift moves every moment by exactly that
    // many seconds, whatever the clock reads, and keeps day markers in place.
    func testReplaySetShift() throws {
        let fc = WatchFixture.forecast()
        let data = try SkuaClient.encode(fc)
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let later = fc.current.time.addingTimeInterval(3 * 3600 + 17)
        let moved = try dec.decode(
            Forecast.self, from: FixtureReplay.shifted(Data(data.utf8), now: later, by: 1020))
        XCTAssertEqual(moved.current.time.timeIntervalSince(fc.current.time), 1020, accuracy: 0.5)
        XCTAssertEqual(moved.daily[0].sunrise.timeIntervalSince(fc.daily[0].sunrise), 1020, accuracy: 0.5)
        XCTAssertEqual(moved.daily[0].date.timeIntervalSince(fc.daily[0].date), 0, accuracy: 0.5)
    }
}
