#if os(iOS)
import Foundation
import WatchConnectivity
import WidgetKit

// WatchLink is the phone's side of the watch connection. After each fetch it
// sends the watch its settings, the place it shows, its saved places, its
// complication designs, and the forecast, so the watch and its complications
// start from fresh data. It
// spends the day's urgent complication pushes only by WatchSync's rule, takes
// settings the watch changed, and trades claims on rain alerts and official
// warnings so one device posts each.
final class WatchLink: NSObject, WCSessionDelegate {
    // shared is the one link in the app.
    static let shared = WatchLink()

    // settingsChanged is posted when the watch changed the shared settings.
    static let settingsChanged = Notification.Name("skua.watch.settingsChanged")

    // changedAtKey records when the settings were last changed on this phone.
    static let changedAtKey = "skua.settings.changedAt"

    // lastUrgentKey records when the last urgent complication push went.
    private static let lastUrgentKey = "skua.watch.lastUrgent"

    // lastRainKey records the rain story of the last urgent push.
    private static let lastRainKey = "skua.watch.lastRain"

    // lastPush is the latest forecast sent, kept so each new context carries it.
    private var lastPush: ForecastPush?

    // mayPost reports whether the system lets this phone post notifications,
    // nil before the first answer is read.
    private var mayPost: Bool?

    // checked is this phone's last good check for warnings where it is.
    private var checked: WarningCheck?

    // placeKey records the last place sent, for a launch that has no forecast yet.
    private static let placeKey = "skua.watch.lastPlace"

    // lastPlace is the last place sent, across launches.
    private var lastPlace: SyncPlace? {
        lastPush?.place ?? UserDefaults.standard.data(forKey: Self.placeKey)
            .flatMap { try? JSONDecoder().decode(SyncPlace.self, from: $0) }
    }

    // toldMayPost is the answer the last context carried.
    private var toldMayPost: Bool?

    // session is the default session, nil where watches are not supported.
    private var session: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    // start activates the session once, early in the app's life.
    func start() {
        guard !TestRun.isOn, let session, session.delegate == nil else { return }
        session.delegate = self
        session.activate()
    }

    // ready reports whether the session is active with the watch app present.
    private var ready: Bool {
        guard let session else { return false }
        return session.activationState == .activated && session.isPaired && session.isWatchAppInstalled
    }

    // settings reads the shared settings as this phone has them.
    static func settings() -> SyncSettings {
        let d = UserDefaults.standard
        return SyncSettings(
            imperial: imperialUnits(),
            severeAlerts: d.object(forKey: "skua.notify") as? Bool ?? true,
            rainAlerts: d.object(forKey: RainAlert.enabledKey) as? Bool ?? true,
            palette: Palette.named(SharedStore.defaults.string(forKey: Theme.themeKey)).id,
            changedAt: Date(timeIntervalSince1970: d.double(forKey: changedAtKey)))
    }

    // settingsEdited marks a settings change on the phone and sends it.
    @MainActor
    func settingsEdited() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.changedAtKey)
        sendContext(shown: lastPush?.place)
    }

    // permissionRead takes the system's answer about notifications, and sends it
    // when the watch has another one. An answer that it may post waits for the
    // first forecast of a launch, since the watch then counts on the phone.
    @MainActor
    func permissionRead(_ answer: Permission) {
        mayPost = answer == .allowed
        if mayPost != toldMayPost, mayPost == false || lastPush != nil { sendContext(shown: lastPlace) }
    }

    // warningsChecked tells the watch this phone has checked the warnings where
    // it is and posted what they called for. Before the first forecast it waits
    // for that to carry it.
    @MainActor
    func warningsChecked(lat: Double, lon: Double, now: Date = Date()) {
        checked = WarningCheck(lat: lat, lon: lon, at: now)
        if let place = lastPush?.place { sendContext(shown: place) }
    }

    // designsEdited sends the complication designs after a change in the
    // builder.
    @MainActor
    func designsEdited() {
        sendContext(shown: lastPush?.place)
    }

    // places reads the phone's saved places in the shape the watch takes.
    private static func places() -> [SyncPlace] {
        PlacesStore.savedList().map { SyncPlace(name: $0.name, lat: $0.lat, lon: $0.lon, zone: nil, isFix: false) }
    }

    // sendContext replaces the watch's view of the phone: settings, shown
    // place, saved places, and the latest forecast.
    @MainActor
    func sendContext(shown: SyncPlace?) {
        guard ready, let session else { return }
        let ctx = PhoneContext(settings: Self.settings(), shown: shown ?? lastPlace,
                               places: Self.places(), sentAt: Date(), designs: DesignStore.saved(),
                               warned: Array(Notifier.posted.suffix(WarningAlert.told)), mayPost: mayPost, checked: checked)
        var dict = WatchSync.pack(ctx, as: WatchSync.contextKey)
        if let lastPush { dict.merge(WatchSync.pack(lastPush, as: WatchSync.forecastKey)) { a, _ in a } }
        guard (try? session.updateApplicationContext(dict)) != nil else { return }
        toldMayPost = ctx.mayPost
    }

    // phoneFetched sends a forecast the phone just fetched. The context always
    // carries it. It also goes as an urgent complication push when a Skua
    // complication is on the watch face and the budget rule allows it.
    @MainActor
    func phoneFetched(_ fc: Forecast, place: SyncPlace, now: Date = Date()) {
        guard ready, let session else { return }
        let push = ForecastPush(forecast: WatchSync.trimmed(fc, now: now), place: place, fetchedAt: now)
        lastPush = push
        UserDefaults.standard.set(try? JSONEncoder().encode(place), forKey: Self.placeKey)
        sendContext(shown: place)
        let d = UserDefaults.standard
        let rain = WatchSync.rainKey(fc, now: now)
        let last = d.object(forKey: Self.lastUrgentKey) as? Double
        guard WatchSync.urgentAllowed(
            remaining: session.remainingComplicationUserInfoTransfers,
            complicationOn: session.isComplicationEnabled,
            lastUrgent: last.map { Date(timeIntervalSince1970: $0) },
            rainChanged: rain != d.string(forKey: Self.lastRainKey), now: now) else { return }
        session.transferCurrentComplicationUserInfo(WatchSync.pack(push, as: WatchSync.forecastKey))
        d.set(now.timeIntervalSince1970, forKey: Self.lastUrgentKey)
        d.set(rain, forKey: Self.lastRainKey)
    }

    // extrasFetched sends the air read that arrives after the forecast for
    // the place last pushed. It rides the latest forecast as the same fetch,
    // which the watch takes for the new read. A read for another place is
    // dropped.
    @MainActor
    func extrasFetched(air: AirQuality?, lat: Double, lon: Double) {
        guard ready, let last = lastPush, air != nil,
              abs(last.place.lat - lat) < 0.02, abs(last.place.lon - lon) < 0.02 else { return }
        let fc = WatchSync.withExtras(last.forecast, air: air)
        guard WatchSync.addsExtras(fc, to: last.forecast) else { return }
        lastPush = ForecastPush(forecast: fc, place: last.place, fetchedAt: last.fetchedAt)
        sendContext(shown: last.place)
    }

    // claim tells the watch the phone has the alert for a rain.
    func claim(_ plan: RainAlert.Plan) {
        guard ready, let session else { return }
        session.transferUserInfo(WatchSync.pack(RainClaim(start: plan.start, fire: plan.fire, by: "phone"),
                                                as: WatchSync.claimKey))
    }

    // claim tells the watch which official warnings the phone has posted. Each
    // context repeats the last few, in case this one is lost.
    func claim(_ warnings: [WeatherAlert]) {
        guard ready, let session else { return }
        session.transferUserInfo(WatchSync.pack(WarningClaim(ids: warnings.map(\.id)), as: WatchSync.warningKey))
    }

    // receive applies what the watch sent: newer settings, or its claim on a
    // rain alert or on official warnings.
    private func receive(_ dict: [String: Any]) {
        if let claim = WatchSync.unpack(WarningClaim.self, from: dict, key: WatchSync.warningKey) {
            Notifier.claimed(claim.ids)
        }
        if let claim = WatchSync.unpack(RainClaim.self, from: dict, key: WatchSync.claimKey) {
            RainAlert.receive(claim)
        }
        guard let remote = WatchSync.unpack(SyncSettings.self, from: dict, key: WatchSync.settingsKey) else { return }
        let local = Self.settings()
        guard WatchSync.newer(local, remote) == remote, remote != local else { return }
        let d = UserDefaults.standard
        d.set(remote.imperial, forKey: "skua.imperial")
        SharedStore.shareUnits()
        d.set(remote.severeAlerts, forKey: "skua.notify")
        d.set(remote.rainAlerts, forKey: RainAlert.enabledKey)
        SharedStore.defaults.set(remote.palette, forKey: Theme.themeKey)
        d.set(remote.changedAt.timeIntervalSince1970, forKey: Self.changedAtKey)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.settingsChanged, object: nil)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // session activationDidCompleteWith needs nothing: each send checks the
    // session's state first.
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}

    // sessionDidBecomeInactive waits for the switch to a new watch to finish.
    func sessionDidBecomeInactive(_ session: WCSession) {}

    // sessionDidDeactivate reactivates for a newly paired watch.
    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    // session didReceiveUserInfo applies a queued transfer from the watch.
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        receive(userInfo)
    }

    // session didReceiveMessage applies a live message from the watch.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(message)
    }
}
#endif
