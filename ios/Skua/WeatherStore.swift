import CoreLocation
import Foundation
import WidgetKit

// WeatherStore loads everything the dashboard shows and republishes it.
@MainActor
final class WeatherStore: ObservableObject {
    // forecast is the current normalized forecast.
    @Published var forecast: Forecast?
    // voice is the skua's line and briefing.
    @Published var voice: Voice?
    // air is the current air quality.
    @Published var air: AirQuality?
    // alerts is the active alert set.
    @Published var alerts: [WeatherAlert] = []
    // warningsUnchecked reports that the last check for warnings failed, so what
    // is shown may be out of date.
    @Published private(set) var warningsUnchecked = false
    // warningActive is true while a warning has the voice, which then speaks only
    // the flat instructions with no art and no correction.
    @Published var warningActive = false
    // fieldNotes are Bonxie's notes on what is happening today, empty on an
    // ordinary day.
    @Published var fieldNotes: [FieldNote] = []
    // wildlife is what was reported near the place lately, nil until loaded.
    @Published var wildlife: Wildlife?
    // wildlifeJSON is the wildlife as the core sent it, for the field notes.
    private var wildlifeJSON = ""
    // notesJSON is the field notes as the core sent them, for event notes.
    private var notesJSON = "[]"
    // eventNotes are the wildlife notes for each outdoor event or plan within
    // the hourly forecast's reach, keyed like flight tiles: "e-" and the event
    // id, or "p-" and the plan id. Events with no note are left out.
    @Published private(set) var eventNotes: [String: [FieldNote]] = [:]
    // outings returns the calendar events and plans to read event notes for,
    // set by whoever owns those stores. It is read once per refresh.
    var outings: @MainActor () -> (events: [CalEvent], plans: [Plan]) = { ([], []) }
    // alertsJSON is the standing alert set as the core sent it.
    private var alertsJSON = ""
    // expiry waits for the next standing warning to end.
    private var expiry: Task<Void, Never>?
    // spoken is what the voice was last asked for, to ask again when a warning ends.
    private var spoken: (level: String, next: CalEvent?)?
    // radar is the radar frame index.
    @Published var radar: Radar?
    // tides is the nearest coast's high and low water, nil when inland or unloaded.
    @Published var tides: Tides?
    // lightning is the near-term storm and strike risk, nil until loaded.
    @Published var lightning: Lightning?
    // aurora is the current auroral activity, nil until loaded.
    @Published var aurora: Aurora?
    // marine is the coastal sea state, nil until loaded and unavailable inland.
    @Published var marine: Marine?
    // fact is today's "this day in history" note, nil until loaded.
    @Published var fact: Fact?
    // failed reports whether the last load hit an error.
    @Published var failed = false
    // placeName labels the location being shown.
    @Published var placeName: String
    // isDeviceFix reports whether the shown location is the GPS fix rather than a saved place.
    @Published private(set) var isDeviceFix: Bool

    // fetchedAt is when the shown forecast was loaded, nil before the first load.
    @Published private(set) var fetchedAt: Date?

    // staleAfter is how old the forecast may get before a return to the
    // foreground reloads it.
    static let staleAfter: TimeInterval = 10 * 60

    // coordinate is the location being shown, starting on the last place shown
    // until a fix arrives. It is nil until there is a first place, and then
    // nothing is fetched.
    @Published private(set) var coordinate: CLLocationCoordinate2D?
    // changes are the moves in today's forecast since yesterday's.
    @Published var changes: [ForecastChange] = []
    // correction is Bonxie's dated note when today's forecast moved since the
    // first one of the day, nil when it has not.
    @Published var correction: String?
    // bonxieArt is the asset name of Bonxie's picture for the current weather,
    // nil during a warning or when no picture fits, since warnings get
    // plain words and no art.
    var bonxieArt: String? {
        guard !warningActive, let art = voice?.art else { return nil }
        return Self.artAsset(art)
    }

    // artAsset turns the core's picture name, e.g. rain, into its asset name,
    // e.g. BonxieRain, nil for the empty name a storm gets.
    static func artAsset(_ art: String) -> String? {
        guard let first = art.first else { return nil }
        return "Bonxie" + first.uppercased() + art.dropFirst()
    }
    // previous is yesterday's last forecast at the coordinate as JSON, empty when
    // the app was not opened here yesterday.
    private var previous = ""
    // feeds are the requests a load makes.
    private let feeds: WeatherFeeds
    // post notifies of the severe ones among some warnings, and reports whether
    // nothing due was left unposted.
    private let post: (_ alerts: [WeatherAlert], _ place: String) async -> Bool
    // history is the last month of weather at the coordinate, as JSON for the
    // voice's notebook facts, empty when it could not be fetched.
    private var history = ""

    // load fetches every panel's data concurrently for the active coordinate. The
    // forecast comes from WeatherKit when it answers and Open-Meteo otherwise, and
    // the voice is spoken from that same forecast once it lands. The warnings wait
    // for none of the others. With no place it fetches nothing.
    func load(level: String, next: CalEvent? = nil) async {
        guard let place = coordinate else { return }
        failed = false
        let zone = await placeZone()
        guard isOn(place) else { return }
        PlaceClock.zone = zone
        let lat = place.latitude
        let lon = place.longitude
        let client = SkuaClient.shared
        async let fc = feeds.forecast(lat, lon)
        async let aq = feeds.air(lat, lon)
        async let warned: Void = loadWarnings(at: place)
        async let rd = feeds.radar()
        async let td = feeds.tides(lat, lon)
        async let lt = feeds.lightning(lat, lon)
        async let au = feeds.aurora(lat, lon)
        async let mr = feeds.marine(lat, lon)
        let md = Calendar.current.dateComponents([.month, .day], from: Date())
        async let ft = feeds.fact(md.month ?? 1, md.day ?? 1)
        async let hs = feeds.history(lat, lon)
        async let wl = feeds.wildlife(lat, lon)
        do {
            let got = try await fc
            guard isOn(place) else { return }
            forecast = got
            fetchedAt = Date()
            if let json = try? SkuaClient.encode(got) {
                let recall = ForecastMemo.record(json, place: ForecastMemo.placeKey(lat: lat, lon: lon))
                let yesterday = recall.yesterday ?? ""
                let moves = (try? await client.changes(forecastJSON: json, previousJSON: yesterday)) ?? []
                let note = await Self.correction(json, recall: recall, client: client)
                guard isOn(place) else { return }
                previous = yesterday
                changes = moves
                correction = note
            }
            Stats.record(forecast: got, place: placeName)
            #if os(iOS)
            let shown = SyncPlace(name: placeName, lat: lat, lon: lon, zone: PlaceClock.zone.identifier, isFix: isDeviceFix)
            if !TestRun.isOn { WatchLink.shared.phoneFetched(got, place: shown) }
            await postRain(got)
            await RainActivityController.check(got, place: placeName, fix: isDeviceFix)
            ControlSnapshot.save(.make(got, place: placeName, imperial: imperialUnits(), now: Date()))
            #else
            await postRain(got)
            #endif
        } catch {
            guard isOn(place) else { return }
            failed = true
        }
        let month = (try? await hs) ?? ""
        await warned
        guard isOn(place) else { return }
        history = month
        await reloadVoice(level: level, next: next, notes: false)
        let (gotAir, gotRadar, gotTides) = (try? await aq, try? await rd, try? await td)
        guard isOn(place) else { return }
        (air, radar, tides) = (gotAir, gotRadar, gotTides)
        let (gotLightning, gotAurora) = (try? await lt, try? await au)
        let (gotMarine, gotFact) = (try? await mr, try? await ft)
        guard isOn(place) else { return }
        (lightning, aurora, marine, fact) = (gotLightning, gotAurora, gotMarine, gotFact)
        #if os(iOS)
        if !TestRun.isOn { WatchLink.shared.extrasFetched(air: air, lat: lat, lon: lon) }
        #endif
        let sightings = (try? await wl) ?? ""
        guard isOn(place) else { return }
        wildlifeJSON = sightings
        wildlife = SkuaClient.decodeWildlife(wildlifeJSON)
        await reloadNotes(level: level)
        guard isOn(place) else { return }
        await postLightning()
    }

    // loadWarnings checks for warnings at a place, and shows and posts them as
    // soon as they come, so no other service holds one back.
    private func loadWarnings(at place: CLLocationCoordinate2D) async {
        let got = try? await feeds.warnings(place.latitude, place.longitude)
        guard isOn(place) else { return }
        takeWarnings(got)
        await postWarnings()
    }

    // takeWarnings applies a check for warnings, nil when it failed. A failed
    // check keeps the warnings already here, since no answer is not an all clear.
    func takeWarnings(_ json: String?) {
        if let json, SkuaClient.readsAlerts(json) {
            alertsJSON = json
            warningsUnchecked = false
        } else {
            warningsUnchecked = true
        }
        dropEnded()
    }

    // dropEnded takes down the warnings that have ended and waits for the next
    // one to end.
    func dropEnded(now: Date = Date()) {
        alertsJSON = SkuaClient.standingAlerts(alertsJSON, now: now)
        alerts = SkuaClient.decodeAlerts(alertsJSON)
        expiry?.cancel()
        expiry = nil
        guard let next = alerts.compactMap(\.end).min() else { return }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self else { return }
            self.dropEnded()
            if let spoken = self.spoken { await self.reloadVoice(level: spoken.level, next: spoken.next, notes: false) }
        }
    }

    // postRain schedules the rain alert a forecast calls for, for the device's
    // own location, and on the phone claims it with the watch.
    private func postRain(_ fc: Forecast) async {
        guard isDeviceFix else { return }
        let name = placeName
        let allowed = await Permission.alerts() == .allowed
        let plan = RainAlert.update(fc, place: name, allowed: allowed)
        #if os(iOS)
        if let plan { WatchLink.shared.claim(plan) }
        #endif
    }

    // postWarnings notifies of the loaded severe alerts, for the device's own
    // location when that is known, and tells the watch once a good check of that
    // location is done.
    private func postWarnings() async {
        guard isDeviceFix || !Notifier.knowsOwnPlace else { return }
        #if os(iOS)
        let checked = isDeviceFix && !warningsUnchecked ? coordinate : nil
        let posted = await post(alerts, placeName)
        if posted, let checked { WatchLink.shared.warningsChecked(lat: checked.latitude, lon: checked.longitude) }
        #else
        _ = await post(alerts, placeName)
        #endif
    }

    // postLightning notifies of a storm close by, for the device's own location
    // when that is known.
    private func postLightning() async {
        guard isDeviceFix || !Notifier.knowsOwnPlace else { return }
        await Notifier.notifyLightning(lightning, place: placeName)
    }

    // postAlerts posts whatever the forecast on screen calls for, for someone
    // who has just turned alerts on.
    func postAlerts() async {
        if let forecast { await postRain(forecast) }
        await postWarnings()
        await postLightning()
    }

    // warnedHere reports a severe warning on screen for the device's own
    // location.
    var warnedHere: Bool {
        isDeviceFix && alerts.contains { $0.severity == "Severe" || $0.severity == "Extreme" }
    }

    // isOn reports whether the place on screen is still the one a load began
    // for, so a slow answer never lands under another place's name.
    private func isOn(_ place: CLLocationCoordinate2D) -> Bool {
        coordinate.map { Self.near(place, $0) } ?? false
    }

    // near reports whether two coordinates share the same weather, a few miles
    // apart at most, as when a phone's fix settles.
    static func near(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Bool {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude)) < 5000
    }

    // clear drops everything that belongs to the place shown until now.
    private func clear() {
        (forecast, voice, air, wildlife, fetchedAt) = (nil, nil, nil, nil, nil)
        (tides, lightning, aurora, marine, correction) = (nil, nil, nil, nil, nil)
        (alerts, fieldNotes, changes, eventNotes) = ([], [], [], [:])
        (alertsJSON, wildlifeJSON, notesJSON, previous, history) = ("", "", "[]", "", "")
        (warningActive, failed, warningsUnchecked) = (false, false, false)
        expiry?.cancel()
    }

    // reloadIfStale reloads when the shown forecast is older than staleAfter, so
    // an app left open since the morning does not keep showing the morning.
    func reloadIfStale(level: String, next: CalEvent? = nil) async {
        if let fetchedAt, Date().timeIntervalSince(fetchedAt) < Self.staleAfter { return }
        await load(level: level, next: next)
    }

    // reloadVoice respeaks the line from the shown forecast, used when the level
    // changes, and rereads the field notes unless notes is false, as during a
    // load, which rereads them once the wildlife lands. An active warning
    // outranks every voice. It makes no fetch and leaves
    // the voice alone when there is no forecast yet.
    func reloadVoice(level: String, next: CalEvent? = nil, notes: Bool = true) async {
        spoken = (level, next)
        guard let forecast, let place = coordinate else { return }
        let ev = Self.voiceEvent(next)
        let client = SkuaClient.shared
        if notes {
            await reloadNotes(level: level)
        }
        let warning = try? await client.warningVoice(alertsJSON: alertsJSON)
        guard isOn(place) else { return }
        if let warning {
            voice = warning
            warningActive = true
            return
        }
        warningActive = false
        let line = try? await client.voice(
            forecast: forecast, previous: previous, history: history, level: level, eventTitle: ev.0, eventWhen: ev.1, eventEpoch: ev.2)
        guard isOn(place) else { return }
        voice = line.map { Self.rainSoonVoice($0, forecast: forecast) }
    }

    // rainSoonVoice swaps the core's line for the minute nowcast when rain
    // starts within the hour, since the core reads only the current hour and
    // would call a dry sky fine for anything. Times are clock times, so the
    // line stays true until the next fetch replaces it.
    static func rainSoonVoice(_ v: Voice, forecast: Forecast, now: Date = Date()) -> Voice {
        guard case .starts(let at, let stops) = Nowcast.outlook(forecast, now: now) else { return v }
        let what = Nowcast.word(forecast, now: now)
        let line: String
        if let stops {
            let mins = max(1, Nowcast.minutesUntil(stops, now: at))
            line = "\(what) starting around \(at.placeTime) and stopping about \(mins) min later. A short one, so wait it out if you can."
        } else {
            line = "\(what) starting around \(at.placeTime). Bring a coat if you are heading out."
        }
        return Voice(line: line, briefing: v.briefing, art: "rain")
    }

    // reloadNotes rereads Bonxie's field notes from the shown forecast, history,
    // and wildlife, then the notes for upcoming outdoor events. It makes no fetch.
    func reloadNotes(level: String) async {
        guard let forecast, let place = coordinate else { return }
        let notes = (try? await SkuaClient.shared.fieldNotesJSON(
            forecast: forecast, history: history, wildlife: wildlifeJSON, level: level)) ?? "[]"
        guard isOn(place) else { return }
        notesJSON = notes
        fieldNotes = SkuaClient.decodeNotes(notesJSON)
        await reloadEventNotes()
    }

    // reloadEventNotes asks the core once for each outdoor event or plan that
    // is not over and starts within the hourly forecast's reach, from the notes
    // already written. It makes no fetch, and no call at all when no note is
    // about wildlife.
    func reloadEventNotes() async {
        guard let forecast, let place = coordinate, let last = forecast.hourly.last?.time,
            fieldNotes.contains(where: { $0.group != nil })
        else {
            eventNotes = [:]
            return
        }
        let now = Date()
        let reach = last.addingTimeInterval(3600)
        let client = SkuaClient.shared
        let (events, plans) = outings()
        var found: [String: [FieldNote]] = [:]
        for e in events where e.end > now && e.start < reach {
            let notes = (try? await client.eventNotes(
                notesJSON: notesJSON, title: e.title, planKind: "", start: e.start, end: e.end,
                at: nil, place: place)) ?? []
            if !notes.isEmpty { found["e-" + e.id] = notes }
        }
        for p in plans where p.end > now && p.start < reach {
            let at = p.place.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
            let notes = (try? await client.eventNotes(
                notesJSON: notesJSON, title: p.title, planKind: p.kind.rawValue, start: p.start, end: p.end,
                at: at, place: place)) ?? []
            if !notes.isEmpty { found["p-\(p.id)"] = notes }
        }
        guard isOn(place) else { return }
        eventNotes = found
    }

    // cardNotes are the notes the wildlife card shows: those open now or
    // opening within a day, the first of each kind. The dusk note fires most
    // evenings, so the card holds it back until mid-afternoon on its own day,
    // which shows it at most once a day. The hour scrub shows it regardless.
    var cardNotes: [FieldNote] {
        let now = Date()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = PlaceClock.zone
        var seen = Set<String>()
        return fieldNotes.filter { n in
            guard n.end > now, n.start < now.addingTimeInterval(86400) else { return false }
            if n.kind == "dusk" {
                let afternoon = cal.date(bySettingHour: Self.duskShownHour, minute: 0, second: 0, of: n.start)
                guard cal.isDate(n.start, inSameDayAs: now), now >= min(afternoon ?? n.start, n.start) else {
                    return false
                }
            }
            return seen.insert(n.kind).inserted
        }
    }

    // duskShownHour is the place's hour from which the card shows the day's
    // dusk note.
    private static let duskShownHour = 15

    // note returns the first note whose window holds the moment, most pressing
    // first, nil when none does. It reads the notes already written.
    func note(at time: Date) -> FieldNote? {
        fieldNotes.first { $0.start <= time && time < $0.end }
    }

    // wildlifeHours lists the start of each forecast hour that falls inside a
    // wildlife note's window, for the hourly strip to mark.
    func wildlifeHours(_ fc: Forecast) -> Set<Date> {
        let windows = fieldNotes.filter { $0.group != nil }
        guard !windows.isEmpty else { return [] }
        return Set(fc.hourly.lazy.map(\.time).filter { t in
            windows.contains { $0.start < t.addingTimeInterval(3600) && t < $0.end }
        })
    }

    // correction asks for a note on how the forecast moved since the first one
    // of the day and stamps it with the time, like a dated notebook amendment.
    private static func correction(_ json: String, recall: ForecastMemo.Recall,
                                   client: SkuaClient) async -> String? {
        guard let first = recall.first, let firstAt = recall.firstAt, first != json else { return nil }
        let since = "the \(firstAt.formatted(date: .omitted, time: .shortened)) forecast"
        guard let line = try? await client.correction(forecastJSON: json, earlierJSON: first, since: since),
              let head = line.first else { return nil }
        let stamp = Date().formatted(date: .omitted, time: .shortened)
        return "\(stamp) correction: \(head.lowercased())\(line.dropFirst())"
    }

    // voiceEvent breaks a calendar event into the primitives the voice takes: a
    // title, a local time string, and the start as Unix seconds. Empty when nil.
    private static func voiceEvent(_ event: CalEvent?) -> (String, String, Int64) {
        guard let event else { return ("", "", 0) }
        let when = event.start.formatted(date: .omitted, time: .shortened)
        return (event.title, when, Int64(event.start.timeIntervalSince1970))
    }

    // init starts on the last place shown, so a relaunch opens where it left
    // off, and on no place at all the first time. It loads from feeds and posts
    // warnings with post.
    init(feeds: WeatherFeeds = .live,
         post: @escaping (_ alerts: [WeatherAlert], _ place: String) async -> Bool = {
             await Notifier.notify(alerts: $0, place: $1)
         }) {
        (self.feeds, self.post) = (feeds, post)
        let last = SharedStore.lastLocation()
        coordinate = last.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        placeName = last?.name ?? ""
        isDeviceFix = last?.fix ?? false
        #if DEBUG && os(iOS)
        // A capture given -SkuaShotLat and -SkuaShotLon shows that place as
        // the phone's own location, named by -SkuaShotName.
        let d = UserDefaults.standard
        if d.object(forKey: "SkuaShotLat") != nil, d.object(forKey: "SkuaShotLon") != nil {
            coordinate = CLLocationCoordinate2D(latitude: d.double(forKey: "SkuaShotLat"), longitude: d.double(forKey: "SkuaShotLon"))
            placeName = d.string(forKey: "SkuaShotName") ?? "Shot"
            isDeviceFix = true
        }
        #endif
    }

    // use switches to a coordinate and label, remembering it for the next
    // launch. Weather for somewhere else is cleared first, so it never shows
    // under the new name.
    func use(_ coord: CLLocationCoordinate2D, name: String, deviceFix: Bool = false) {
        if !isOn(coord) { clear() }
        coordinate = coord
        placeName = name
        isDeviceFix = deviceFix
        SharedStore.saveLocation(lat: coord.latitude, lon: coord.longitude, name: name, fix: deviceFix)
        if deviceFix { WidgetPlaces.recordFix(lat: coord.latitude, lon: coord.longitude, name: name) }
        WidgetCenter.shared.reloadAllTimelines()
    }

    // isShowing reports whether a saved place is the one on screen. It
    // compares coordinates, so two places with the same name stay apart.
    func isShowing(_ p: SavedPlace) -> Bool {
        guard !isDeviceFix, let coordinate else { return false }
        return abs(coordinate.latitude - p.lat) < 0.0001 && abs(coordinate.longitude - p.lon) < 0.0001
    }

    // useFix switches to the GPS fix right away, labeled "My location", so a load
    // started next reads the new coordinate.
    func useFix(_ coord: CLLocationCoordinate2D) {
        use(coord, name: "My location", deviceFix: true)
    }

    // nameFix renames the GPS fix to its locality by reverse geocoding, leaving
    // "My location" when the geocoder has nothing or the place has changed since.
    func nameFix(_ coord: CLLocationCoordinate2D) async {
        guard let city = await cityName(for: coord) else { return }
        guard isDeviceFix, let coordinate, coordinate.latitude == coord.latitude,
            coordinate.longitude == coord.longitude
        else { return }
        use(coord, name: city, deviceFix: true)
    }

    // cityName reverse geocodes a coordinate to its locality, nil when the geocoder has
    // nothing.
    // placeZone returns the time zone at the shown coordinate: the device's for
    // the GPS fix, otherwise the reverse geocoder's, cached per coordinate, and
    // the device's when the geocoder has nothing. A debug capture that replays
    // a recording by a set shift runs in a zone picked to cancel the shift, so
    // it gets the device's zone too.
    private func placeZone() async -> TimeZone {
        guard !isDeviceFix, let coordinate else { return .current }
        #if DEBUG
        if FixtureReplay.isOn, FixtureReplay.shift != nil { return .current }
        #endif
        let key = "\(coordinate.latitude),\(coordinate.longitude)"
        if let zone = Self.zones[key] { return zone }
        let loc = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let zone = (try? await CLGeocoder().reverseGeocodeLocation(loc))?.first?.timeZone else {
            return .current
        }
        Self.zones[key] = zone
        return zone
    }

    // zones caches reverse geocoded time zones by coordinate.
    private static var zones: [String: TimeZone] = [:]

    func cityName(for coord: CLLocationCoordinate2D) async -> String? {
        let loc = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        let marks = try? await CLGeocoder().reverseGeocodeLocation(loc)
        return marks?.first?.locality
    }
}
