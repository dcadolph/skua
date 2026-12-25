import Foundation
import UserNotifications

// RainAlert keeps one local notification pending for rain about to start, built
// from the latest nowcast. Each fetch replaces it under the same identifier, so
// alerts never stack, and a fetch that shows the hour dry withdraws it.
enum RainAlert {
    // identifier is the one stable id every rain alert uses.
    static let identifier = "skua.rain.soon"

    // lead is how long before the start the alert fires.
    static let lead: TimeInterval = 5 * 60

    // enabledKey is the setting that turns rain alerts on and off, on by default.
    static let enabledKey = "skua.notify.rain"

    // startKey records the start time of the rain last alerted, so a later
    // fetch of the same rain does not alert again.
    private static let startKey = "skua.rain.alertStart"

    // fireKey records when that alert fires or fired.
    private static let fireKey = "skua.rain.alertFire"

    // sameRain is how far two start times may sit apart and still be the same
    // rain, since each fetch nudges the start a few minutes.
    private static let sameRain: TimeInterval = 20 * 60

    // enabled reports whether rain alerts are on: the severe alerts switch and
    // the rain switch must both be on.
    static var enabled: Bool {
        let d = defaults
        return (d.object(forKey: "skua.notify") as? Bool ?? true) && (d.object(forKey: enabledKey) as? Bool ?? true)
    }

    // queue runs every change to the pending alert, in order, off the main
    // thread. Withdrawing a pending alert waits for the notification service
    // to reply, and a reply that is slow or never comes must not freeze the
    // app.
    private static let queue = DispatchQueue(label: "com.dcadolph.skua.rainalert")

    // withdraw removes the pending rain alert.
    private static func withdraw() {
        queue.async {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
        }
    }

    // peerKey records the other device's latest claim on a rain alert.
    private static let peerKey = "skua.rain.peerClaim"

    // defaults is where the switches and the alert record live: the App Group
    // on the watch, where the synced settings land, the app's own elsewhere.
    static var defaults: UserDefaults {
        #if os(watchOS)
        SharedStore.defaults
        #else
        .standard
        #endif
    }

    // Plan is the alert a nowcast calls for.
    struct Plan: Equatable {
        // fire is when the notification shows.
        let fire: Date
        // start is when the rain starts.
        let start: Date
        // title is the notification's headline.
        let title: String
        // body is the notification's text.
        let body: String
    }

    // plan returns the alert the forecast calls for, nil when the nowcast shows
    // no rain starting within the hour after a dry spell. It is pure so tests
    // can check the wording against the data.
    static func plan(_ fc: Forecast, now: Date = Date()) -> Plan? {
        guard case .starts(let start, let stops) = Nowcast.outlook(fc, now: now) else { return nil }
        let what = Nowcast.word(fc, now: now)
        var body = "\(what) starting around \(start.placeTime)"
        if let stops {
            let mins = max(1, Nowcast.minutesUntil(stops, now: start))
            body += " and lasting about \(mins) minute\(mins == 1 ? "" : "s")."
        } else if let end = Nowcast.reach(fc, now: now) {
            body += ", and still falling at \(end.placeTime)."
        } else {
            body += "."
        }
        let fire = max(now, start.addingTimeInterval(-lead))
        return Plan(fire: fire, start: start, title: "\(what) soon", body: body)
    }

    // Decision is what a fetch does to the pending rain alert.
    enum Decision: Equatable {
        // withdraw removes any pending alert: the hour is dry, alerts are
        // off, or the other device has this one.
        case withdraw
        // keep leaves things be: this rain was already alerted here.
        case keep
        // schedule posts the alert for this plan.
        case schedule(Plan)
    }

    // decide is the rule for one fetch, pure so tests can check it. Off or no
    // rain withdraws. A rain the other device already claimed, a start within
    // twenty minutes of its claim, withdraws, so the person is told once. A
    // device that defers to the other withdraws, except from a rain it has
    // pending, which the other leaves to it by its claim. A rain this device
    // already alerted is kept. Anything else is scheduled.
    static func decide(plan: Plan?, enabled: Bool, defers: Bool, lastStart: Date?, lastFire: Date?,
                       peer: RainClaim?, now: Date) -> Decision {
        guard enabled, let plan else { return .withdraw }
        if let peer, abs(peer.start.timeIntervalSince(plan.start)) < sameRain,
           now.timeIntervalSince(peer.fire) < 2 * 3600 {
            return .withdraw
        }
        let had = lastStart.map { abs(plan.start.timeIntervalSince($0)) < sameRain } ?? false
        if defers { return had && lastFire.map { $0 > now } ?? false ? .keep : .withdraw }
        if had, let lastFire, lastFire <= now { return .keep }
        return .schedule(plan)
    }

    // receive records the other device's claim on a rain alert and withdraws
    // this device's pending one for the same rain.
    static func receive(_ claim: RainClaim, now: Date = Date()) {
        if let data = try? JSONEncoder().encode(claim) { defaults.set(data, forKey: peerKey) }
        let d = defaults
        let lastStart = d.double(forKey: startKey)
        let lastFire = d.double(forKey: fireKey)
        if lastStart > 0, lastFire > now.timeIntervalSince1970,
           abs(claim.start.timeIntervalSince1970 - lastStart) < sameRain {
            withdraw()
            d.removeObject(forKey: fireKey)
        }
    }

    // forgetPeer drops the other device's claim, for one that will not post it.
    static func forgetPeer() { defaults.removeObject(forKey: peerKey) }

    #if DEBUG
    // forgetForCapture clears the alert record when a debug capture passes
    // -SkuaForgetAlert, so a replayed rain alerts again.
    static func forgetForCapture() {
        guard ProcessInfo.processInfo.arguments.contains("-SkuaForgetAlert") else { return }
        [startKey, fireKey, peerKey].forEach { defaults.removeObject(forKey: $0) }
    }
    #endif

    // peer is the other device's latest claim, nil when there is none.
    static var peer: RainClaim? {
        defaults.data(forKey: peerKey).flatMap { try? JSONDecoder().decode(RainClaim.self, from: $0) }
    }

    // update schedules, replaces, or withdraws the rain alert after a fetch,
    // and returns the plan it scheduled so the caller can claim it with the
    // other device, nil when it scheduled nothing. defers is set when the
    // other device owns the alert for this place. allowed is whether the
    // system lets this device post: without it nothing is scheduled or claimed,
    // so the other device still speaks.
    @discardableResult
    static func update(_ fc: Forecast, place: String, allowed: Bool, now: Date = Date(), defers: Bool = false) -> Plan? {
        guard !TestRun.isOn else { return nil }
        let d = defaults
        let lastStart = d.object(forKey: startKey) as? Double
        let lastFire = d.object(forKey: fireKey) as? Double
        let decision = decide(
            plan: plan(fc, now: now), enabled: enabled && allowed, defers: defers,
            lastStart: lastStart.map { Date(timeIntervalSince1970: $0) },
            lastFire: lastFire.map { Date(timeIntervalSince1970: $0) }, peer: peer, now: now)
        guard case .schedule(let plan) = decision else {
            if decision == .withdraw {
                withdraw()
                if let lastFire, lastFire > now.timeIntervalSince1970 { d.removeObject(forKey: fireKey) }
            }
            return nil
        }
        let content = UNMutableNotificationContent()
        content.title = alertTitle(plan.title, place: place)
        content.body = plan.body
        content.sound = .default
        content.threadIdentifier = identifier
        let wait = plan.fire.timeIntervalSince(now)
        let trigger = wait >= 1 ? UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false) : nil
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        queue.async { UNUserNotificationCenter.current().add(request) }
        d.set(plan.start.timeIntervalSince1970, forKey: startKey)
        d.set(plan.fire.timeIntervalSince1970, forKey: fireKey)
        return plan
    }
}

// alertTitle puts the place an alert is for at the front of its first line.
func alertTitle(_ what: String, place: String) -> String {
    "\(place.isEmpty || place == "My location" ? "Your location" : place): \(what)"
}

// AlertPresenter shows Skua's alerts as banners while Skua is open, since the
// system otherwise holds a notification back from the app in front, and a
// rain alert that fires while the forecast is on screen still matters.
final class AlertPresenter: NSObject, UNUserNotificationCenterDelegate {
    // shared is the one presenter, set as the notification center's delegate.
    static let shared = AlertPresenter()

    // install makes the presenter the notification center's delegate.
    static func install() {
        UNUserNotificationCenter.current().delegate = shared
    }

    // userNotificationCenter willPresent shows the alert as a banner with sound.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
