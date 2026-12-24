#if os(iOS)
import ActivityKit
import Foundation

// RainActivityController starts, updates, and ends the rain Live Activity by
// RainActivity's rules. It runs after every forecast fetch, in the background
// check, and when the app comes to the front, so an activity whose rain has
// come and gone is ended at the first chance and never left behind.
@MainActor
enum RainActivityController {
    // enabled reports whether the setting is on, on by default.
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: RainActivity.enabledKey) as? Bool ?? true
    }

    // permitted reports whether the system allows Skua's Live Activities. A
    // debug capture reads as allowed, so its pictures show the switch as set.
    static var permitted: Bool {
        CaptureRun.isOn || ActivityAuthorizationInfo().areActivitiesEnabled
    }

    // running is the live activity, if one is up.
    private static var running: Activity<RainActivityAttributes>? {
        Activity<RainActivityAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale }
    }

    // told reads the record of the rain the last activity was for.
    private static var told: RainActivity.Told? {
        UserDefaults.standard.data(forKey: RainActivity.toldKey)
            .flatMap { try? JSONDecoder().decode(RainActivity.Told.self, from: $0) }
    }

    // remember records the rain an activity is for.
    private static func remember(_ s: RainActivity.State) {
        UserDefaults.standard.set(try? JSONEncoder().encode(RainActivity.told(s)), forKey: RainActivity.toldKey)
    }

    // allowed reports whether this run may touch activities: never in a
    // debug capture unless the capture asks for the activity.
    private static var allowed: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SkuaShotActivity") { return true }
        #endif
        return !TestRun.isOn
    }

    // check applies the rules to a fresh forecast for a place. fix is set
    // when the place is the phone's own location, the only place the
    // activity follows, as with rain alerts.
    static func check(_ fc: Forecast, place: String, fix: Bool, now: Date = Date()) async {
        guard allowed else { return }
        #if DEBUG
        let fix = fix || ProcessInfo.processInfo.arguments.contains("-SkuaShotActivity")
        #endif
        let live = running
        let action = RainActivity.decide(
            plan: RainActivity.plan(fc, now: now), running: live?.content.state,
            enabled: enabled && ActivityAuthorizationInfo().areActivitiesEnabled, fix: fix, told: told, now: now)
        switch action {
        case .none:
            break
        case .start(let s):
            // Only an activity that really started counts as told, so one the
            // system refused is tried again.
            let started = try? Activity.request(
                attributes: RainActivityAttributes(place: place), content: content(s), pushType: nil)
            if started != nil { remember(s) }
        case .update(let s):
            remember(s)
            await live?.update(content(s))
        case .end:
            await endAll()
        }
        endExtras()
    }

    // sweep ends an activity whose rain has come and gone, with no forecast
    // to hand: when the app comes to the front, or a background check could
    // not fetch.
    static func sweep(now: Date = Date()) async {
        guard allowed else { return }
        for a in Activity<RainActivityAttributes>.activities where RainActivity.overdue(a.content.state, now: now) {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }

    // endAll ends every rain activity at once, as when the setting is turned
    // off.
    static func endAll() async {
        for a in Activity<RainActivityAttributes>.activities {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }

    // nextWake is when the background check should next run to end the
    // activity, nil when none is up.
    static var nextWake: Date? {
        running?.content.state.done
    }

    // content wraps a state with when it goes stale and how much it matters
    // beside other activities: more the nearer the rain.
    private static func content(_ s: RainActivity.State) -> ActivityContent<RainActivity.State> {
        let mins = max(0, s.target.timeIntervalSinceNow / 60)
        return ActivityContent(state: s, staleDate: s.stale, relevanceScore: max(10, 100 - mins))
    }

    // endExtras ends all but the first activity, should two ever be up.
    private static func endExtras() {
        let all = Activity<RainActivityAttributes>.activities
        guard all.count > 1 else { return }
        for a in all.dropFirst() {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
#endif
