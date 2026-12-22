import XCTest

@testable import Skua

// RainActivityTests checks when the rain countdown starts, updates, and ends.
final class RainActivityTests: XCTestCase {
    private let now = WatchFixture.now

    override func setUp() {
        PlaceClock.zone = TimeZone(identifier: "UTC")!
    }

    // forecast is a dry sky now with rain falling over the given minutes of
    // the next hour.
    private func forecast(wet: Range<Int>, condition: String = "Cloudy") -> Forecast {
        let minutes = (0..<61).map { i in
            MinutePoint(time: now.addingTimeInterval(Double(i) * 60), mmPerHour: wet.contains(i) ? 1.5 : 0,
                        chance: wet.contains(i) ? 1 : 0,
                        kind: wet.contains(i) ? "rain" : "none")
        }
        return WatchFixture.forecast(current: WatchFixture.current(condition: condition), minutes: minutes)
    }

    // at is a moment minutes from now.
    private func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    // state is a countdown read now.
    private func state(_ phase: RainActivity.State.Phase, _ target: Double, stop: Double? = nil) -> RainActivity.State {
        RainActivity.State(phase: phase, word: "Rain", target: at(target), stop: stop.map(at), asOf: now)
    }

    // testPlanCountsToTheRain checks the countdown targets the start, with the
    // stop when it falls within the hour.
    func testPlanCountsToTheRain() {
        let s = RainActivity.plan(forecast(wet: 20..<35), now: now)
        XCTAssertEqual(s, state(.starts, 20, stop: 35))
        let long = RainActivity.plan(forecast(wet: 40..<61), now: now)
        XCTAssertEqual(long?.phase, .starts)
        XCTAssertEqual(long?.target, at(40))
        XCTAssertNil(long?.stop)
    }

    // testPlanCountsToTheStop checks rain falling now counts down to its stop.
    func testPlanCountsToTheStop() {
        let s = RainActivity.plan(forecast(wet: 0..<30), now: now)
        XCTAssertEqual(s, state(.stops, 30, stop: 30))
    }

    // testPlanNothingNear checks a dry hour, or rain all hour, shows nothing.
    func testPlanNothingNear() {
        XCTAssertNil(RainActivity.plan(forecast(wet: 0..<0), now: now))
        XCTAssertNil(RainActivity.plan(forecast(wet: 0..<61), now: now))
        XCTAssertNil(RainActivity.plan(WatchFixture.forecast(), now: now))
    }

    // testDecideStartsOnce checks a new rain starts a countdown and the same
    // rain, already told, does not start another after it was swiped away.
    func testDecideStartsOnce() {
        let plan = state(.starts, 20, stop: 35)
        XCTAssertEqual(RainActivity.decide(plan: plan, running: nil, enabled: true, fix: true, told: nil, now: now),
                       .start(plan))
        let told = RainActivity.told(state(.starts, 25, stop: 38))
        XCTAssertEqual(RainActivity.decide(plan: plan, running: nil, enabled: true, fix: true, told: told, now: now), .none)
        let earlier = RainActivity.Told(start: at(-120), stop: at(-100))
        XCTAssertEqual(RainActivity.decide(plan: plan, running: nil, enabled: true, fix: true, told: earlier, now: now),
                       .start(plan))
    }

    // testToldRainStoppingStaysAway checks a countdown swiped away before the
    // rain began does not return when the same rain begins to stop.
    func testToldRainStoppingStaysAway() {
        let told = RainActivity.told(state(.starts, -15))
        let stopping = state(.stops, 20, stop: 20)
        XCTAssertTrue(RainActivity.isTold(stopping, told: told, now: now))
        XCTAssertEqual(RainActivity.decide(plan: stopping, running: nil, enabled: true, fix: true, told: told, now: now),
                       .none)
        let old = RainActivity.Told(start: at(-180), stop: nil)
        XCTAssertFalse(RainActivity.isTold(stopping, told: old, now: now))
    }

    // testDecideUpdatesOnlyOnAMinute checks a running countdown follows the
    // forecast, but not for a nudge of seconds.
    func testDecideUpdatesOnlyOnAMinute() {
        let running = state(.starts, 20, stop: 35)
        var nudged = running
        nudged.target = running.target.addingTimeInterval(30)
        nudged.asOf = at(1)
        XCTAssertEqual(RainActivity.decide(plan: nudged, running: running, enabled: true, fix: true, told: nil, now: now),
                       .none)
        let moved = state(.starts, 24, stop: 35)
        XCTAssertEqual(RainActivity.decide(plan: moved, running: running, enabled: true, fix: true, told: nil, now: now),
                       .update(moved))
        let began = state(.stops, 14, stop: 14)
        XCTAssertEqual(RainActivity.decide(plan: began, running: running, enabled: true, fix: true, told: nil, now: now),
                       .update(began))
    }

    // testDecideEnds checks the countdown ends when the setting goes off or
    // the rain leaves the hour, and stays when another place is looked up.
    func testDecideEnds() {
        let running = state(.starts, 20)
        XCTAssertEqual(RainActivity.decide(plan: running, running: running, enabled: false, fix: true, told: nil, now: now),
                       .end)
        XCTAssertEqual(RainActivity.decide(plan: nil, running: running, enabled: true, fix: true, told: nil, now: now), .end)
        XCTAssertEqual(RainActivity.decide(plan: nil, running: running, enabled: true, fix: false, told: nil, now: now),
                       .none)
        XCTAssertEqual(RainActivity.decide(plan: nil, running: nil, enabled: false, fix: true, told: nil, now: now), .none)
        XCTAssertEqual(RainActivity.decide(plan: running, running: nil, enabled: true, fix: false, told: nil, now: now),
                       .none)
    }

    // testOverdueEndsWithoutAForecast checks a countdown whose rain has come
    // and gone ends with no fresh forecast, a short grace after its last
    // moment.
    func testOverdueEndsWithoutAForecast() {
        let s = state(.starts, 20, stop: 35)
        XCTAssertFalse(RainActivity.overdue(s, now: at(36)))
        XCTAssertTrue(RainActivity.overdue(s, now: at(37)))
        let open = state(.starts, 20)
        XCTAssertTrue(RainActivity.overdue(open, now: at(22)))
        XCTAssertEqual(s.stale, at(21))
    }

    // testWording checks the lines the activity shows.
    func testWording() {
        let s = state(.starts, 20, stop: 35)
        XCTAssertEqual(s.headline(now: now), "Rain in 20 min")
        XCTAssertEqual(s.headline(now: at(19.5)), "Rain in 1 min")
        XCTAssertEqual(s.headline(now: at(21)), "Rain due now")
        XCTAssertEqual(s.detail, "Starts \(at(20).placeTime), stops about \(at(35).placeTime)")
        XCTAssertEqual(state(.starts, 20).detail, "Starts around \(at(20).placeTime)")
        let stop = state(.stops, 12, stop: 12)
        XCTAssertEqual(stop.headline(now: now), "Rain ends in 12 min")
        XCTAssertEqual(stop.detail, "Stops about \(at(12).placeTime)")
        XCTAssertEqual(stop.symbol, "cloud.sun.fill")
    }
}
