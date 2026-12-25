import Foundation
import UserNotifications
import WatchConnectivity
import WidgetKit

// WatchPrefs are the watch's settings, kept in the App Group so the
// complications read the same ones: the place it follows, the phone's last
// word, and the shared settings.
enum WatchPrefs {
    // choiceKey holds the place choice as JSON.
    private static let choiceKey = "skua.watch.place"
    // contextKey holds the phone's last context as JSON.
    private static let contextKey = "skua.watch.phoneContext"
    // changedAtKey records when the shared settings last changed.
    static let changedAtKey = "skua.settings.changedAt"

    // choice is the place the watch follows, its own location by default.
    static var choice: WatchPlaceChoice {
        get {
            SharedStore.defaults.data(forKey: choiceKey)
                .flatMap { try? JSONDecoder().decode(WatchPlaceChoice.self, from: $0) } ?? .here
        }
        set {
            SharedStore.defaults.set(try? JSONEncoder().encode(newValue), forKey: choiceKey)
        }
    }

    // warnedKey holds the ids of the official warnings either device posted.
    private static let warnedKey = "skua.watch.warned"

    // warned are the ids of the warnings either device posted, the newest last.
    static var warned: [String] {
        get { SharedStore.defaults.stringArray(forKey: warnedKey) ?? [] }
        set { SharedStore.defaults.set(newValue, forKey: warnedKey) }
    }

    // unclaimedKey holds the ids of the warnings the phone has not been told of.
    private static let unclaimedKey = "skua.watch.unclaimed"

    // unclaimed are the ids of warnings the watch posted before it could tell
    // the phone.
    static var unclaimed: [String] {
        get { SharedStore.defaults.stringArray(forKey: unclaimedKey) ?? [] }
        set { SharedStore.defaults.set(newValue, forKey: unclaimedKey) }
    }

    // context is the phone's last context, nil before the phone first sent one.
    static var context: PhoneContext? {
        get {
            SharedStore.defaults.data(forKey: contextKey).flatMap {
                let d = JSONDecoder()
                d.dateDecodingStrategy = .iso8601
                return try? d.decode(PhoneContext.self, from: $0)
            }
        }
        set {
            let e = JSONEncoder()
            e.dateEncodingStrategy = .iso8601
            SharedStore.defaults.set(newValue.flatMap { try? e.encode($0) }, forKey: contextKey)
        }
    }

    // settings are the shared settings as the watch has them.
    static var settings: SyncSettings {
        get {
            let d = SharedStore.defaults
            return SyncSettings(
                imperial: imperialUnits(),
                severeAlerts: d.object(forKey: "skua.notify") as? Bool ?? true,
                rainAlerts: d.object(forKey: RainAlert.enabledKey) as? Bool ?? true,
                palette: Palette.named(d.string(forKey: Theme.themeKey)).id,
                changedAt: Date(timeIntervalSince1970: d.double(forKey: changedAtKey)))
        }
        set {
            let d = SharedStore.defaults
            d.set(newValue.imperial, forKey: "skua.imperial")
            d.set(newValue.severeAlerts, forKey: "skua.notify")
            d.set(newValue.rainAlerts, forKey: RainAlert.enabledKey)
            d.set(newValue.palette, forKey: Theme.themeKey)
            d.set(newValue.changedAt.timeIntervalSince1970, forKey: changedAtKey)
            Theme.reload()
        }
    }
}

// WatchLink is the watch's side of the phone connection. It takes the
// phone's settings, places, and forecasts, keeps the complications on the
// newest forecast for the place the watch follows, sends settings changed on
// the watch, and trades claims on rain alerts and official warnings so one
// device posts each.
@MainActor
final class WatchLink: NSObject, WCSessionDelegate {
    // shared is the one link in the app.
    static let shared = WatchLink()

    // store is the app's store, told when a pushed forecast lands.
    weak var store: WatchStore?

    // start activates the session once, early in the app's life.
    func start() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // isUp reports whether the link can carry word to the phone.
    nonisolated static var isUp: Bool {
        WCSession.isSupported() && WCSession.default.activationState == .activated
    }

    // pending reports whether the phone has queued data not yet delivered,
    // which a background wake waits on.
    var pending: Bool {
        WCSession.isSupported() && WCSession.default.hasContentPending
    }

    // sendSettings sends settings changed on the watch to the phone.
    func sendSettings(_ s: SyncSettings) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        WCSession.default.transferUserInfo(WatchSync.pack(s, as: WatchSync.settingsKey))
    }

    // claim tells the phone the watch has the alert for a rain.
    func claim(_ plan: RainAlert.Plan) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        WCSession.default.transferUserInfo(
            WatchSync.pack(RainClaim(start: plan.start, fire: plan.fire, by: "watch"), as: WatchSync.claimKey))
    }

    // claim tells the phone the watch has posted official warnings. The ids wait
    // when the link is not up yet, and go once it is.
    func claim(_ ids: [String], up: Bool = WatchLink.isUp) {
        let all = WarningAlert.remember(ids, in: WatchPrefs.unclaimed)
        guard !all.isEmpty else { return }
        guard up else {
            WatchPrefs.unclaimed = all
            return
        }
        WCSession.default.transferUserInfo(WatchSync.pack(WarningClaim(ids: all), as: WatchSync.warningKey))
        WatchPrefs.unclaimed = []
    }

    // receive applies what the phone sent: its context, a forecast, or a
    // claim on a rain alert or on official warnings.
    func receive(_ dict: [String: Any]) {
        var refused = false
        if let ctx = WatchSync.unpack(PhoneContext.self, from: dict, key: WatchSync.contextKey) {
            let before = WatchPrefs.context
            WatchPrefs.context = ctx
            Self.heard(ctx.warned ?? [])
            let local = WatchPrefs.settings
            let merged = WatchSync.newer(local, ctx.settings)
            if merged != local {
                WatchPrefs.settings = merged
                WidgetCenter.shared.reloadAllTimelines()
            }
            if let designs = ctx.designs { Self.take(designs) }
            store?.objectWillChange.send()
            refused = ctx.mayPost == false && before?.mayPost != false
            if let peer = RainAlert.peer, !WatchSync.holds(peer, context: ctx) { RainAlert.forgetPeer() }
            if let store, store.placeless, ctx.shown != nil { Task { await store.refresh() } }
        }
        if let push = WatchSync.unpack(ForecastPush.self, from: dict, key: WatchSync.forecastKey) {
            Self.take(push, store: store)
        }
        // This follows the forecast, so it reads the one that came along.
        if refused { Self.takeOver() }
        if let claim = WatchSync.unpack(RainClaim.self, from: dict, key: WatchSync.claimKey),
           WatchSync.holds(claim, context: WatchPrefs.context) {
            RainAlert.receive(claim)
        }
        if let claim = WatchSync.unpack(WarningClaim.self, from: dict, key: WatchSync.warningKey) {
            Self.heard(claim.ids)
        }
    }

    // takeOver posts what the phone was trusted with, now that it may not post.
    private static func takeOver() {
        guard let cached = WatchCache.load() else { return }
        WatchStore.checkWarnings(lat: cached.lat, lon: cached.lon, own: WatchStore.owns(cached))
        alertNext(cached)
    }

    // alertNext runs the rain alert for a forecast after any still on its way,
    // so the newest forecast has the last word.
    private static func alertNext(_ stored: WatchCache.Stored) {
        let earlier = alerting
        alerting = Task {
            await earlier?.value
            await alert(stored)
        }
    }

    // heard records the warnings the phone has posted, so the watch does not,
    // and takes the watch's own copy down when the word came late.
    private static func heard(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        WatchPrefs.warned = WarningAlert.remember(ids, in: WatchPrefs.warned)
        UNUserNotificationCenter.current().removeDeliveredNotifications(
            withIdentifiers: ids.map(WarningAlert.watchRequest))
    }

    // take saves a pushed forecast when it is for the place the watch follows
    // and newer than the cache, or the same fetch with a new air read,
    // then refreshes every complication from it.
    static func take(_ push: ForecastPush, store: WatchStore?) {
        guard WatchSync.accepts(push.place, choice: WatchPrefs.choice) else { return }
        let cached = WatchCache.load()
        let had = cached.map {
            ForecastPush(forecast: $0.forecast, place: SyncPlace(name: $0.place, lat: $0.lat, lon: $0.lon, zone: $0.zone, isFix: false),
                         fetchedAt: $0.fetchedAt)
        }
        guard WatchSync.takes(push, cached: had) else { return }
        let stored = WatchCache.Stored(
            forecast: push.forecast, fetchedAt: push.fetchedAt, place: push.place.name,
            zone: push.place.zone ?? cached?.zone ?? TimeZone.current.identifier,
            lat: push.place.lat, lon: push.place.lon,
            own: WatchSync.warnsFor(push.place, choice: WatchPrefs.choice, located: WatchStore.located))
        WatchCache.save(stored)
        WidgetCenter.shared.reloadAllTimelines()
        WatchKinds.relevant.forEach { WidgetCenter.shared.invalidateRelevance(ofKind: $0) }
        store?.show(stored)
        WatchStore.checkWarnings(lat: stored.lat, lon: stored.lon, own: WatchStore.owns(stored))
        alertNext(stored)
    }

    // alerting is the alert for a pushed forecast on its way out, which a
    // background wake waits on.
    private(set) static var alerting: Task<Void, Never>?

    // take replaces the watch's designs with the phone's when they differ,
    // then redraws the design complications and refreshes the list of
    // designs the complication picker offers.
    static func take(_ designs: [SavedDesign]) {
        let fitted = DesignStore.decode(DesignStore.encode(designs))
        guard fitted != DesignStore.saved() else { return }
        DesignStore.save(fitted)
        WatchKinds.designs.forEach { WidgetCenter.shared.reloadTimelines(ofKind: $0) }
        WidgetCenter.shared.invalidateConfigurationRecommendations()
    }

    // alert runs the rain alert for a forecast the watch now shows, deferring
    // to the phone by WatchSync's rule, and claims what it schedules.
    static func alert(_ stored: WatchCache.Stored) async {
        let allowed = await Permission.alerts() == .allowed
        let here = SyncPlace(name: stored.place, lat: stored.lat, lon: stored.lon, zone: stored.zone, isFix: false)
        let defers = WatchSync.watchDefers(context: WatchPrefs.context, watchPlace: here, now: Date())
        if let plan = RainAlert.update(stored.forecast, place: stored.place, allowed: allowed, defers: defers) {
            shared.claim(plan)
        }
    }

    // alertWarnings posts the Severe and Extreme warnings held for a place that
    // neither device has posted, deferring to the phone by WatchSync's rule,
    // and claims what it posts.
    static func alertWarnings(lat: Double, lon: Double) async {
        let held = WatchWarnings.shared.held(lat: lat, lon: lon)
        guard !held.isEmpty else { return }
        let allowed = await Permission.alerts() == .allowed
        // The name comes with the forecast, which may have failed.
        let name = WatchCache.load().flatMap { abs($0.lat - lat) < 0.02 && abs($0.lon - lon) < 0.02 ? $0.place : nil } ?? ""
        let here = SyncPlace(name: name, lat: lat, lon: lon, zone: nil, isFix: false)
        let now = Date()
        let due = WarningAlert.due(
            held, enabled: allowed && WatchPrefs.settings.severeAlerts,
            defers: WatchSync.watchDefersWarnings(context: WatchPrefs.context, watchPlace: here, now: now),
            seen: WatchPrefs.warned, now: now)
        let posted = await WarningAlert.post(due) { a in
            UNNotificationRequest(
                identifier: WarningAlert.watchRequest(a.id), content: WarningAlert.content(a, place: name), trigger: nil)
        }
        guard !posted.isEmpty else { return }
        WatchPrefs.warned = WarningAlert.remember(posted.map(\.id), in: WatchPrefs.warned)
        shared.claim(posted.map(\.id))
    }

    // session activationDidCompleteWith picks up a context that arrived
    // while the app was not running, and sends the claims that waited.
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {
        let box = SendableDict(session.receivedApplicationContext)
        Task { @MainActor in
            if !box.dict.isEmpty { self.receive(box.dict) }
            self.claim([])
        }
    }

    // session didReceiveApplicationContext applies the phone's latest state.
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext ctx: [String: Any]) {
        let box = SendableDict(ctx)
        Task { @MainActor in self.receive(box.dict) }
    }

    // session didReceiveUserInfo applies a queued or urgent complication push.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let box = SendableDict(userInfo)
        Task { @MainActor in self.receive(box.dict) }
    }
}

// SendableDict carries a property list across to the main actor. Its values
// are plist types, which are safe to hand over.
struct SendableDict: @unchecked Sendable {
    // dict is the dictionary carried.
    let dict: [String: Any]

    // init wraps a dictionary.
    init(_ dict: [String: Any]) { self.dict = dict }
}
