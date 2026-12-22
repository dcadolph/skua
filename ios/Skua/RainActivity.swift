import Foundation
#if os(iOS)
import ActivityKit
#endif

// RainActivity holds the rules for the rain Live Activity, the countdown that
// sits on the Lock Screen and in the Dynamic Island while the minute forecast
// shows rain starting or stopping within the hour. The rules are pure so tests
// can check them; RainActivityController carries them out.
enum RainActivity {
    // enabledKey is the setting that turns the Live Activity on and off, on by
    // default.
    static let enabledKey = "skua.rainActivity"

    // toldKey records the rain the last activity was for, so a rain the person
    // already saw, or swiped away, does not start another.
    static let toldKey = "skua.rainActivity.told"

    // grace is how long past its last moment an activity may stay before it is
    // ended, covering a fetch that nudges the time a minute or two.
    static let grace: TimeInterval = 2 * 60

    // sameRain is how far apart two times may sit and still be the same rain,
    // the rain alert's own window, so both agree on what one rain is.
    static let sameRain: TimeInterval = 20 * 60

    // State is what the activity shows.
    struct State: Codable, Hashable, Sendable {
        // Phase is which edge of the rain the activity counts down to.
        enum Phase: String, Codable, Hashable, Sendable {
            // starts counts down to the rain starting.
            case starts
            // stops counts down to the rain stopping.
            case stops
        }

        // phase is which edge it counts to.
        var phase: Phase
        // word names what falls, e.g. "Rain" or "Snow".
        var word: String
        // target is the moment counted down to.
        var target: Date
        // stop is when the rain should stop, when that is within the hour.
        var stop: Date?
        // asOf is when the forecast behind this state was read, the start of
        // the hour the activity draws.
        var asOf: Date

        // last is the activity's final moment: the stop when it is known,
        // else the target.
        var last: Date { stop ?? target }

        // done is when the activity has nothing left to say and ends.
        var done: Date { last.addingTimeInterval(RainActivity.grace) }

        // stale is when the countdown has run out and the activity needs a
        // fresh forecast to say more.
        var stale: Date { target.addingTimeInterval(60) }

        // headline is the activity's main line for a moment, e.g. "Rain in
        // 12 min".
        func headline(now: Date) -> String {
            let mins = max(0, Int((target.timeIntervalSince(now) / 60).rounded(.up)))
            switch phase {
            case .starts: return mins == 0 ? "\(word) due now" : "\(word) in \(mins) min"
            case .stops: return mins == 0 ? "\(word) ending now" : "\(word) ends in \(mins) min"
            }
        }

        // detail is the line under it: when it starts and stops, or when it
        // stops.
        var detail: String {
            switch phase {
            case .starts:
                if let stop { return "Starts \(target.placeTime), stops about \(stop.placeTime)" }
                return "Starts around \(target.placeTime)"
            case .stops:
                return "Stops about \(target.placeTime)"
            }
        }

        // symbol is the picture for the phase: a rain or snow cloud before it
        // starts, a clearing sky before it stops.
        var symbol: String {
            switch phase {
            case .starts: return word == "Snow" ? "cloud.snow.fill" : "cloud.rain.fill"
            case .stops: return "cloud.sun.fill"
            }
        }
    }

    // Told is the rain the last activity was for.
    struct Told: Codable, Equatable, Sendable {
        // start is when that rain was to start, nil when it was already
        // falling.
        var start: Date?
        // stop is when it was to stop, nil when not within the hour.
        var stop: Date?
    }

    // Action is what one check does to the activity.
    enum Action: Equatable {
        // none leaves things as they are.
        case none
        // start begins an activity with this state.
        case start(State)
        // update changes the running activity to this state.
        case update(State)
        // end ends the running activity at once.
        case end
    }

    // plan returns what the activity should show for a forecast, nil when
    // the minute forecast shows no rain starting or stopping within the hour.
    static func plan(_ fc: Forecast, now: Date) -> State? {
        let hour = now.addingTimeInterval(3600)
        let word = Nowcast.word(fc, now: now)
        switch Nowcast.outlook(fc, now: now) {
        case .starts(let at, let stops):
            guard at <= hour else { return nil }
            return State(phase: .starts, word: word, target: at, stop: stops.flatMap { $0 <= hour ? $0 : nil }, asOf: now)
        case .falling(let stops):
            guard let stops, stops > now, stops <= hour else { return nil }
            return State(phase: .stops, word: word, target: stops, stop: stops, asOf: now)
        case .dry, .unknown:
            return nil
        }
    }

    // isTold reports whether a plan is the rain an earlier activity was for:
    // its start near the earlier start, its stop near the earlier stop, or a
    // stop for a rain the earlier activity saw begin in the last ninety
    // minutes.
    static func isTold(_ plan: State, told: Told?, now: Date) -> Bool {
        guard let told else { return false }
        if plan.phase == .starts, let s = told.start, abs(plan.target.timeIntervalSince(s)) < sameRain {
            return true
        }
        if let a = plan.stop, let b = told.stop, abs(a.timeIntervalSince(b)) < sameRain {
            return true
        }
        if plan.phase == .stops, let s = told.start, s <= now, now.timeIntervalSince(s) < 90 * 60 {
            return true
        }
        return false
    }

    // decide is the rule for one check. Off, or no rain near, ends a running
    // activity. A forecast for somewhere other than the phone's own location
    // changes nothing, so looking up another city leaves the countdown be.
    // A running one is updated when the forecast moves it a minute or more. A new one starts only for a rain no earlier
    // activity was for, so a swiped away countdown stays away.
    static func decide(plan: State?, running: State?, enabled: Bool, fix: Bool, told: Told?, now: Date) -> Action {
        guard enabled else { return running == nil ? .none : .end }
        guard fix else { return .none }
        guard let plan else { return running == nil ? .none : .end }
        if let running {
            return close(plan, running) ? .none : .update(plan)
        }
        if plan.done <= now || isTold(plan, told: told, now: now) { return .none }
        return .start(plan)
    }

    // close reports whether two states read the same to the minute, whenever
    // their forecasts were read.
    static func close(_ a: State, _ b: State) -> Bool {
        guard a.phase == b.phase, a.word == b.word, abs(a.target.timeIntervalSince(b.target)) < 60 else { return false }
        switch (a.stop, b.stop) {
        case (nil, nil): return true
        case let (x?, y?): return abs(x.timeIntervalSince(y)) < 60
        default: return false
        }
    }

    // told is the record a state leaves behind.
    static func told(_ s: State) -> Told {
        Told(start: s.phase == .starts ? s.target : nil, stop: s.stop)
    }

    // overdue reports whether a running activity should end with no forecast
    // to check it against, as when the app wakes with no network.
    static func overdue(_ running: State, now: Date) -> Bool {
        now >= running.done
    }
}

#if os(iOS)
// RainActivityAttributes is the Live Activity's fixed part: the place it is
// for. The changing part is RainActivity.State.
struct RainActivityAttributes: ActivityAttributes {
    // ContentState is the countdown that changes as forecasts arrive.
    typealias ContentState = RainActivity.State

    // place is the place's name.
    var place: String
}
#endif
