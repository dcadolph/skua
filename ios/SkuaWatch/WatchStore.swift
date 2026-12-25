import CoreLocation
import Foundation
import OSLog
import UserNotifications
import WatchKit
import WidgetKit

// WatchStore fetches the forecast on the watch itself from Apple Weather, for
// the watch's own location, or the last place it knew, and shares it with the
// complications through the App Group cache.
@MainActor
final class WatchStore: NSObject, ObservableObject, CLLocationManagerDelegate {
    // refreshID names the scheduled background refresh.
    static let refreshID = "com.dcadolph.skua.watch.refresh"

    // forecast is the latest forecast, nil until the first fetch lands.
    @Published private(set) var forecast: Forecast?
    // place is the forecast place's name, empty when unknown.
    @Published private(set) var place = ""
    // failed reports whether the last fetch failed.
    @Published private(set) var failed = false
    // placeless reports that there is nowhere to look: nothing from the phone,
    // no saved place, and no location.
    @Published private(set) var placeless = false
    // refreshed reports whether the first refresh since launch has finished.
    @Published private(set) var refreshed = false
    // manager finds the watch's location.
    private let manager = CLLocationManager()
    // fix resumes the pending location request.
    private var fix: CheckedContinuation<CLLocation?, Never>?
    // answered resumes whoever waits for the person's answer about location.
    private var answered: CheckedContinuation<Void, Never>?
    // log records fetch failures for device debugging.
    private static let log = Logger(subsystem: "com.dcadolph.Skua", category: "watch")
    // busy guards against overlapping refreshes.
    private var busy = false
    // waiting resumes whoever waits for the refresh on its way.
    private var waiting: [CheckedContinuation<Void, Never>] = []
    // again is the check the person asks for by hand.
    private(set) lazy var again = CheckAgain { [weak self] in await self?.checkAgain(force: $0, byHand: $1) }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        if let cached = WatchCache.load() {
            show(cached)
        }
        AlertPresenter.install()
        WatchLink.shared.store = self
        if !Self.isFixture { WatchLink.shared.start() }
    }

    // refresh fetches a new forecast unless the cached one is still fresh, or
    // always when force is set. A debug capture given -SkuaWatchFixture
    // replays the fixture instead. The warnings are asked for alongside, never
    // ahead of it, and byHand says a person asked, which passes their limit.
    func refresh(force: Bool = false, byHand: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer {
            busy = false
            refreshed = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
        #if DEBUG
        if let fixture = Self.fixture() {
            WatchCache.save(fixture)
            SharedStore.defaults.set(true, forKey: WatchCache.fixtureKey)
            // A capture's designs file stands in for the phone's send.
            let designs = FileManager.default.temporaryDirectory.appendingPathComponent("skua-watch-designs.json")
            if let data = try? Data(contentsOf: designs) { WatchLink.take(DesignStore.decode(data)) }
            show(fixture)
            // A capture's warnings file stands in for the Weather Service, and
            // -SkuaWatchUnchecked for a check that failed.
            let answer = FileManager.default.temporaryDirectory.appendingPathComponent("skua-watch-warnings.json")
            let warnings = (try? Data(contentsOf: answer)).flatMap { try? NationalWeatherService.read($0, status: 200) }
            WatchWarnings.shared.replay(
                warnings ?? [], failed: UserDefaults.standard.bool(forKey: "SkuaWatchUnchecked"),
                lat: fixture.lat, lon: fixture.lon)
            // -SkuaWatchNoWeather stands in for a forecast that never came, and
            // -SkuaWatchElsewhere for one still showing another place: "here", or
            // a place's name.
            if UserDefaults.standard.bool(forKey: "SkuaWatchNoWeather") { (forecast, failed) = (nil, true) }
            if let to = UserDefaults.standard.string(forKey: "SkuaWatchElsewhere") {
                WatchWarnings.shared.replay(warnings ?? [], failed: false, lat: fixture.lat + 1, lon: fixture.lon)
                WatchWarnings.shared.follow(.init(
                    lat: fixture.lat + 1, lon: fixture.lon, name: to == "here" ? nil : to, zone: .current))
            }
            WidgetCenter.shared.reloadAllTimelines()
            // -SkuaWatchAlert runs the real alerts on the recording.
            if UserDefaults.standard.bool(forKey: "SkuaWatchAlert") {
                await requestAlerts()
                RainAlert.forgetForCapture()
                await WatchLink.alert(fixture)
                await WatchLink.alertWarnings(lat: fixture.lat, lon: fixture.lon)
            }
            return
        }
        SharedStore.defaults.removeObject(forKey: WatchCache.fixtureKey)
        #endif
        // The complications and the phone keep the cache fresh for its own place,
        // so the watch checks it has not left that place.
        var fix: CLLocation?
        if !force, let cached = WatchCache.load(), Date().timeIntervalSince(cached.fetchedAt) < WatchCache.freshFor {
            show(cached)
            refreshed = true
            if Self.fixedPlace() == nil { fix = await location() }
        }
        if !force, let cached = WatchCache.load(), Date().timeIntervalSince(cached.fetchedAt) < WatchCache.freshFor,
           fix.map({ WatchCache.covers(cached, $0.coordinate.latitude, $0.coordinate.longitude) }) ?? true {
            schedule(after: cached.forecast)
            // The complications refresh this cache without asking for warnings.
            Self.checkWarnings(lat: cached.lat, lon: cached.lon, own: Self.owns(cached), byHand: byHand)
            return
        }
        let cached = WatchCache.load()
        let chosen = Self.fixedPlace()
        var loc = fix
        if chosen == nil, loc == nil { loc = await location() }
        // With no location of its own yet, the watch follows the phone.
        let fixed = chosen ?? (loc == nil && cached == nil ? WatchPrefs.context?.shown : nil)
        guard let lat = fixed?.lat ?? loc?.coordinate.latitude ?? cached?.lat,
              let lon = fixed?.lon ?? loc?.coordinate.longitude ?? cached?.lon else {
            placeless = true
            return
        }
        placeless = false
        WatchCache.hasPlace = true
        let own = fixed.map { WatchSync.warnsFor($0, choice: WatchPrefs.choice, located: Self.located) }
            ?? (loc != nil || cached.map(Self.owns) ?? false)
        let named = fixed.flatMap { $0.isFix ? nil : $0 }
        follow(.init(lat: lat, lon: lon, name: named?.name,
                     zone: named == nil ? .current : named?.zone.flatMap(TimeZone.init(identifier:))))
        Self.checkWarnings(lat: lat, lon: lon, own: own, byHand: byHand)
        do {
            let near = cached.map { abs($0.lat - lat) < 0.05 && abs($0.lon - lon) < 0.05 } ?? false
            let fc = AirReads.carry(
                into: try await WeatherKitProvider.forecast(lat: lat, lon: lon), from: cached?.forecast, near: near, now: Date())
            var (name, zone) = await Self.naming(lat: lat, lon: lon, cached: cached, isFix: loc != nil, fc: fc)
            if let fixed {
                name = fixed.name
                zone = fixed.zone.flatMap(TimeZone.init(identifier:)) ?? zone
            }
            let stored = WatchCache.Stored(
                forecast: fc, fetchedAt: Date(), place: name, zone: zone.identifier, lat: lat, lon: lon, own: own)
            WatchCache.save(stored)
            show(stored)
            failed = false
            WidgetCenter.shared.reloadAllTimelines()
            WatchKinds.relevant.forEach { WidgetCenter.shared.invalidateRelevance(ofKind: $0) }
            await WatchLink.alert(stored)
            schedule(after: fc)
        } catch {
            Self.log.error("watch forecast failed: \(String(describing: error), privacy: .public)")
            failed = true
            schedule(after: forecast)
        }
    }

    // follow turns the warnings to a place whose forecast is on its way, and
    // looks up a named place's time zone when the phone did not send it.
    private func follow(_ spot: WatchWarnings.Spot) {
        WatchWarnings.shared.follow(spot)
        guard spot.zone == nil else { return }
        Task {
            let at = CLLocation(latitude: spot.lat, longitude: spot.lon)
            guard let zone = (try? await CLGeocoder().reverseGeocodeLocation(at))?.first?.timeZone else { return }
            WatchWarnings.shared.learn(zone, for: spot)
        }
    }

    // checkAgain refreshes after any refresh already on its way, which may be
    // leaving the warnings alone, and returns once both answers are in.
    private func checkAgain(force: Bool, byHand: Bool) async {
        while busy { await idle() }
        await refresh(force: force, byHand: byHand)
        await WatchWarnings.shared.asking?.value
    }

    // idle returns once the refresh on its way has finished.
    private func idle() async {
        await withCheckedContinuation { waiting.append($0) }
    }

    // refreshInBackground refreshes during a background wake, or waits for the
    // refresh already on its way, and returns once any warning is posted.
    func refreshInBackground() async {
        if busy { await idle() } else { await refresh(force: true) }
        await Self.warning?.value
    }

    // warning is the latest check for warnings and the alerts it calls for,
    // which a background wake waits on.
    private(set) static var warning: Task<Void, Never>?

    // watched is the place last checked for warnings, and whether the watch may
    // post them, nil before the first check of a launch.
    private static var watched: (lat: Double, lon: Double, own: Bool)?

    // recheckWarnings checks again where the watch last did, which may be a
    // place whose forecast has not come, or at the cached forecast's place.
    static func recheckWarnings() {
        if let watched {
            checkWarnings(lat: watched.lat, lon: watched.lon, own: watched.own)
        } else if let cached = WatchCache.load() {
            checkWarnings(lat: cached.lat, lon: cached.lon, own: owns(cached))
        }
    }

    // checkWarnings asks for a place's official warnings, then posts what they
    // call for when own says the place is one to post for. A test run or a
    // capture stays off the network.
    static func checkWarnings(lat: Double, lon: Double, own: Bool, byHand: Bool = false) {
        guard !isTest, !isFixture else { return }
        watched = (lat, lon, own)
        WatchWarnings.shared.check(lat: lat, lon: lon, byHand: byHand)
        let (earlier, asking) = (warning, WatchWarnings.shared.asking)
        warning = Task {
            await earlier?.value
            await asking?.value
            if own { await WatchLink.alertWarnings(lat: lat, lon: lon) }
        }
    }

    // owns reports whether a cached place is one the watch posts warnings for.
    static func owns(_ stored: WatchCache.Stored) -> Bool {
        stored.own ?? (WatchPrefs.choice == .here)
    }

    // located reports whether the watch may use its own location.
    static var located: Bool { Permission(CLLocationManager().authorizationStatus) == .allowed }

    // fixedPlace is the place the watch follows when it is not its own
    // location: the phone's shown place or a saved one, nil for here, and nil
    // when it follows the phone and the phone has not said where it is yet.
    static func fixedPlace() -> SyncPlace? {
        switch WatchPrefs.choice {
        case .here: return nil
        case .phone: return WatchPrefs.context?.shown
        case .saved(let p): return p
        }
    }

    // show puts a cached forecast on screen in its place's clock.
    func show(_ stored: WatchCache.Stored) {
        PlaceClock.zone = TimeZone(identifier: stored.zone) ?? .current
        forecast = stored.forecast
        place = stored.place
        placeless = false
        WatchWarnings.shared.show(lat: stored.lat, lon: stored.lon)
    }

    // schedule asks watchOS for the next background refresh: in about 15
    // minutes while rain is within the hour, about 30 otherwise. watchOS only
    // grants it while a Skua complication is on the active face.
    private func schedule(after fc: Forecast?) {
        let soon = fc.flatMap { Nowcast.wetWindow($0) } != nil
        let when = Date().addingTimeInterval(soon ? 15 * 60 : 30 * 60)
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: when, userInfo: Self.refreshID as NSString) { _ in }
    }

    // isFixture reports whether a debug capture launched the app with
    // -SkuaWatchFixture, which keeps it off the network and free of prompts.
    static var isFixture: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-SkuaWatchFixture")
        #else
        return false
        #endif
    }

    // isTest reports whether the app is hosting its unit tests.
    static var isTest: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        return false
        #endif
    }

    // startPage is the page a debug capture opens on, from -SkuaWatchPage,
    // and Now otherwise.
    static var startPage: Int {
        #if DEBUG
        return UserDefaults.standard.integer(forKey: "SkuaWatchPage")
        #else
        return 0
        #endif
    }

    // startPath is what a debug capture opens over the pages, from
    // -SkuaWatchPath, and nothing otherwise.
    static var startPath: [String] {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "SkuaWatchPath").map { [$0] } ?? []
        #else
        return []
        #endif
    }

    // startLink is a link a debug capture opens with, from -SkuaWatchLink,
    // standing in for a tap on a complication, nil otherwise.
    static var startLink: WatchRoute.Target? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "SkuaWatchLink").flatMap(URL.init(string:)).flatMap(WatchRoute.parse)
        #else
        return nil
        #endif
    }

    // startHour is the hour a debug capture selects on the Hours page, from
    // -SkuaWatchHour, and this hour otherwise.
    static var startHour: Double {
        #if DEBUG
        return UserDefaults.standard.double(forKey: "SkuaWatchHour")
        #else
        return 0
        #endif
    }

    // galleryPage is the complication a debug capture lays out in every
    // family, or "sheets" for the contact sheets, from -SkuaWatchGallery,
    // nil for the normal app.
    static var galleryPage: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "SkuaWatchGallery")
        #else
        return nil
        #endif
    }

    // requestAlerts asks once for permission to post alerts, then posts any
    // warning that came before the answer.
    func requestAlerts() async {
        _ = await Permission.askAlerts()
        Self.recheckWarnings()
    }

    // naming returns the place's name and time zone: the cached ones when the
    // coordinate has not moved far, else the reverse geocoder's, with the
    // watch's own zone for its own location.
    private static func naming(lat: Double, lon: Double, cached: WatchCache.Stored?,
                               isFix: Bool, fc: Forecast) async -> (String, TimeZone) {
        let inferred = PlaceClock.inferred(fc)
        if let cached, abs(cached.lat - lat) < 0.05, abs(cached.lon - lon) < 0.05, !cached.place.isEmpty {
            if isFix { return (cached.place, .current) }
            return (cached.place, Self.zone(kept: TimeZone(identifier: cached.zone), inferred: inferred, at: fc.daily.first?.date ?? fc.current.time))
        }
        let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon)).first
        let zone = isFix ? .current : (mark?.timeZone ?? inferred ?? .current)
        return (mark?.locality ?? "", zone)
    }

    // zone is a place's zone: the one kept from before, unless the forecast's
    // own day boundaries put the place at another offset, which means the
    // kept zone was a guess. The offsets are compared at the day's start,
    // where the inferred zone is right even on a daylight saving day.
    nonisolated static func zone(kept: TimeZone?, inferred: TimeZone?, at date: Date) -> TimeZone {
        guard let kept else { return inferred ?? .current }
        guard let inferred, kept.secondsFromGMT(for: date) != inferred.secondsFromGMT(for: date) else { return kept }
        return inferred
    }

    // location asks for one location fix, nil when it is denied or fails. The
    // first time it waits for the person's answer, which it only asks for with
    // the app in front.
    private func location() async -> CLLocation? {
        if Permission(manager.authorizationStatus) == .notAsked {
            guard WKApplication.shared().applicationState != .background else { return nil }
            await withCheckedContinuation { c in
                answered = c
                manager.requestWhenInUseAuthorization()
            }
        }
        guard Permission(manager.authorizationStatus) == .allowed else { return nil }
        return await withCheckedContinuation { c in
            fix = c
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard Permission(status) != .notAsked else { return }
            answered?.resume()
            answered = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            fix?.resume(returning: locations.last)
            fix = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            fix?.resume(returning: nil)
            fix = nil
        }
    }

    #if DEBUG
    // fixture decodes the recorded forecast in the app's tmp folder when the
    // app was launched with -SkuaWatchFixture, nil otherwise. The place and
    // zone come from -SkuaWatchFixturePlace and -SkuaWatchFixtureZone.
    private static func fixture() -> WatchCache.Stored? {
        guard isFixture else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("skua-watch-fixture.json")
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let raw = try? Data(contentsOf: url) else { return nil }
        let data = FixtureReplay.isOn ? FixtureReplay.shifted(raw) : raw
        guard let fc = try? dec.decode(Forecast.self, from: data) else {
            return nil
        }
        let d = UserDefaults.standard
        return WatchCache.Stored(
            forecast: fc, fetchedAt: Date(), place: d.string(forKey: "SkuaWatchFixturePlace") ?? "",
            zone: d.string(forKey: "SkuaWatchFixtureZone") ?? TimeZone.current.identifier,
            lat: fc.location.lat, lon: fc.location.lon)
    }
    #endif
}
