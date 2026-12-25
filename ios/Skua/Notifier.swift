#if os(iOS)
import BackgroundTasks
#endif
import CoreLocation
import Foundation
import UserNotifications

// Notifier surfaces severe weather as local notifications: lightning-bearing
// storm warnings, floods, and anything else the NWS marks Severe or Extreme.
// Real-time push arrives with the hosted backend; this covers the phone today.
enum Notifier {
    // refreshTaskID is the background refresh identifier.
    static let refreshTaskID = "com.dcadolph.skua.refresh"

    // seenKey tracks already-notified alerts so each fires once.
    private static let seenKey = "skua.notified"

    // postedKey tracks the alerts this phone posted itself, which it tells the
    // watch. Those the watch posted are only in seenKey.
    private static let postedKey = "skua.notified.here"

    // posted are the ids of the alerts this phone posted last, the newest last.
    static var posted: [String] { UserDefaults.standard.stringArray(forKey: postedKey) ?? [] }

    // claimed records the warnings the watch has posted, so the phone does not
    // post them again.
    static func claimed(_ ids: [String]) { remember(ids, under: seenKey) }

    // remember adds ids to a stored list, the newest last.
    private static func remember(_ ids: [String], under key: String) {
        let d = UserDefaults.standard
        d.set(WarningAlert.remember(ids, in: d.stringArray(forKey: key) ?? []), forKey: key)
    }

    // lightningSeenKey tracks the last notified storm so each fires once.
    private static let lightningSeenKey = "skua.lightning.notified"

    // scheduleReminder fires a one-off local notification at a future moment, used
    // by the flight plan's remind-me action. It asks for permission first so a tap
    // works even before the app has been granted alerts.
    static func scheduleReminder(at date: Date, title: String, body: String) {
        guard date > Date() else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let id = "reminder-\(Int(date.timeIntervalSince1970))"
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    // notify raises one notification per unseen severe alert, unless alerts are
    // switched off or the system does not allow them, and claims them with the
    // watch. It reports whether nothing due was left unposted. A post that fails
    // is forgotten, so the next check tries it again.
    @discardableResult
    static func notify(alerts: [WeatherAlert], place: String) async -> Bool {
        guard !TestRun.isOn else { return false }
        guard UserDefaults.standard.object(forKey: "skua.notify") as? Bool ?? true else { return false }
        let allowed = await Permission.alerts() == .allowed
        let due = WarningAlert.due(
            alerts, enabled: allowed, defers: false, seen: UserDefaults.standard.stringArray(forKey: seenKey) ?? [], now: Date())
        guard !due.isEmpty else { return allowed }
        remember(due.map(\.id), under: seenKey)
        let posted = await WarningAlert.post(due) { a in
            UNNotificationRequest(identifier: a.id, content: WarningAlert.content(a, place: place), trigger: nil)
        }
        let missed = due.map(\.id).filter { id in !posted.contains { $0.id == id } }
        UserDefaults.standard.set(
            (UserDefaults.standard.stringArray(forKey: seenKey) ?? []).filter { !missed.contains($0) }, forKey: seenKey)
        guard !posted.isEmpty else { return false }
        remember(posted.map(\.id), under: postedKey)
        #if os(iOS)
        WatchLink.shared.claim(posted)
        #endif
        return missed.isEmpty
    }

    // notifyLightning raises one notification when a storm is imminent or the
    // risk runs high, unless alerts are off here or in the system, deduped by
    // the storm's hour.
    static func notifyLightning(_ lightning: Lightning?, place: String) async {
        guard !TestRun.isOn else { return }
        guard UserDefaults.standard.object(forKey: "skua.notify") as? Bool ?? true else { return }
        guard let l = lightning, l.hasNext, l.imminent || l.level >= 3 else { return }
        guard await Permission.alerts() == .allowed else { return }
        let id = "lightning-\(Int(l.next.timeIntervalSince1970))"
        guard UserDefaults.standard.string(forKey: lightningSeenKey) != id else { return }
        let content = UNMutableNotificationContent()
        content.title = alertTitle(l.imminent ? "Storm closing in" : "\(l.risk.capitalized) storm risk", place: place)
        content.body = l.headline
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: id, content: content, trigger: nil))
        UserDefaults.standard.set(id, forKey: lightningSeenKey)
    }

    // scheduleRefresh asks the system for a background check in about 30
    // minutes, or sooner when wake asks to end a rain countdown then. The
    // system decides the actual timing.
    static func scheduleRefresh(wake: Date? = nil) {
        #if os(iOS)
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        req.earliestBeginDate = min(Date(timeIntervalSinceNow: 30 * 60), max(Date(timeIntervalSinceNow: 60), wake ?? .distantFuture))
        try? BGTaskScheduler.shared.submit(req)
        #endif
    }

    // ownPlace is the device's last own location, nil when there is none or the
    // person has turned location off.
    private static var ownPlace: SharedPlace? {
        switch CLLocationManager().authorizationStatus {
        case .denied, .restricted: nil
        default: WidgetPlaces.fix()
        }
    }

    // knowsOwnPlace reports whether alerts have the device's own location to
    // follow.
    static var knowsOwnPlace: Bool { ownPlace != nil }

    // backgroundCheck fetches alerts for the device's own location, or the last
    // shown place when that is not known, and notifies. It also refreshes the
    // rain alert and the rain countdown for the device's own location. A
    // countdown with no forecast to check it against ends once its rain has
    // come and gone. With no place at all there is nothing to check.
    static func backgroundCheck() async {
        let last = SharedStore.lastLocation()
        guard let loc = WidgetPlaces.watched(fix: ownPlace, last: last) else {
            scheduleRefresh()
            return
        }
        #if os(iOS)
        WatchLink.shared.start()
        await WatchLink.shared.permissionRead(await Permission.alerts())
        #endif
        if let found = try? await SkuaClient.shared.alerts(lat: loc.lat, lon: loc.lon) {
            let posted = await notify(alerts: found.alerts, place: loc.name)
            #if os(iOS)
            if posted, loc.here { await WatchLink.shared.warningsChecked(lat: loc.lat, lon: loc.lon) }
            #endif
        }
        let fc = loc.here ? try? await WeatherKitProvider.forecastWithFallback(lat: loc.lat, lon: loc.lon) : nil
        if let fc {
            let allowed = await Permission.alerts() == .allowed
            #if os(iOS)
            await WatchLink.shared.phoneFetched(
                fc, place: SyncPlace(name: loc.name, lat: loc.lat, lon: loc.lon, zone: TimeZone.current.identifier, isFix: true))
            if let plan = RainAlert.update(fc, place: loc.name, allowed: allowed) { WatchLink.shared.claim(plan) }
            // The control shows the place on screen, which may be another one.
            if last?.fix == true { ControlSnapshot.save(.make(fc, place: loc.name, imperial: imperialUnits(), now: Date())) }
            #else
            RainAlert.update(fc, place: loc.name, allowed: allowed)
            #endif
        }
        #if os(iOS)
        if let fc {
            await RainActivityController.check(fc, place: loc.name, fix: true)
        } else {
            await RainActivityController.sweep()
        }
        scheduleRefresh(wake: await RainActivityController.nextWake)
        #else
        scheduleRefresh()
        #endif
    }
}
