import Foundation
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
// the watch, and trades rain alert claims so one device posts each alert.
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

    // receive applies what the phone sent: its context, a forecast, or a
    // claim on a rain alert.
    func receive(_ dict: [String: Any]) {
        if let ctx = WatchSync.unpack(PhoneContext.self, from: dict, key: WatchSync.contextKey) {
            WatchPrefs.context = ctx
            let local = WatchPrefs.settings
            let merged = WatchSync.newer(local, ctx.settings)
            if merged != local {
                WatchPrefs.settings = merged
                WidgetCenter.shared.reloadAllTimelines()
            }
            if let designs = ctx.designs { Self.take(designs) }
            store?.objectWillChange.send()
            if let store, store.placeless, ctx.shown != nil { Task { await store.refresh() } }
        }
        if let push = WatchSync.unpack(ForecastPush.self, from: dict, key: WatchSync.forecastKey) {
            Self.take(push, store: store)
        }
        if let claim = WatchSync.unpack(RainClaim.self, from: dict, key: WatchSync.claimKey) {
            RainAlert.receive(claim)
        }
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
            lat: push.place.lat, lon: push.place.lon)
        WatchCache.save(stored)
        WidgetCenter.shared.reloadAllTimelines()
        WatchKinds.relevant.forEach { WidgetCenter.shared.invalidateRelevance(ofKind: $0) }
        store?.show(stored)
        WatchStore.checkWarnings(lat: stored.lat, lon: stored.lon)
        alerting = Task { await alert(stored) }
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

    // session activationDidCompleteWith picks up a context that arrived
    // while the app was not running.
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {
        let box = SendableDict(session.receivedApplicationContext)
        Task { @MainActor in if !box.dict.isEmpty { self.receive(box.dict) } }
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
