import Foundation

// SyncSettings are the settings the phone and the watch share: one set,
// edited on either side, where the later edit wins.
struct SyncSettings: Codable, Equatable {
    // imperial picks °F and mph over °C and km/h.
    var imperial: Bool
    // severeAlerts is the weather alerts switch, which rain alerts sit under.
    var severeAlerts: Bool
    // rainAlerts is the rain starting soon switch.
    var rainAlerts: Bool
    // palette is the everyday palette's id.
    var palette: String = Palette.storm.id
    // changedAt is when a person last changed any of them, on either side.
    var changedAt: Date
}

// SyncPlace is a place as the phone shares it with the watch.
struct SyncPlace: Codable, Equatable, Hashable {
    // name is the place's name.
    let name: String
    // lat is the latitude.
    let lat: Double
    // lon is the longitude.
    let lon: Double
    // zone is the place's time zone identifier, nil when the phone has none.
    let zone: String?
    // isFix reports whether this is the phone's own location.
    let isFix: Bool

    // near reports whether two places are within about two kilometers.
    func near(_ o: SyncPlace) -> Bool {
        abs(lat - o.lat) < 0.02 && abs(lon - o.lon) < 0.02
    }
}

// PhoneContext is the phone's latest state for the watch: the settings, the
// place it shows, and its saved places.
struct PhoneContext: Codable {
    // settings are the shared settings.
    let settings: SyncSettings
    // shown is the place the phone shows, nil before its first load.
    let shown: SyncPlace?
    // places are the phone's saved places.
    let places: [SyncPlace]
    // sentAt is when the phone sent it.
    let sentAt: Date
    // designs are the complication designs made on the phone, nil from a
    // phone that sends none, which leaves the watch's copy alone.
    var designs: [SavedDesign]? = nil
    // warned are the ids of the official warnings the phone posted last, nil
    // from a phone that sends none.
    var warned: [String]? = nil
    // mayPost reports whether the system lets the phone post notifications,
    // nil from a phone that does not say, which is taken as one that may.
    var mayPost: Bool? = nil
    // checked is the phone's last good check for warnings, nil before one, when
    // the watch posts them itself.
    var checked: WarningCheck? = nil
}

// WarningCheck is the phone's last good check for official warnings where it
// is, with whatever it called for posted.
struct WarningCheck: Codable, Equatable {
    // lat is the latitude checked.
    let lat: Double
    // lon is the longitude checked.
    let lon: Double
    // at is when the check was finished.
    let at: Date
}

// ForecastPush is a forecast the phone fetched, sent for the watch's
// complications so they need not wait for their own fetch.
struct ForecastPush: Codable {
    // forecast is the forecast, trimmed to what the watch shows.
    let forecast: Forecast
    // place is where it is for.
    let place: SyncPlace
    // fetchedAt is when the phone fetched it.
    let fetchedAt: Date
}

// RainClaim tells the other device that this one has the alert for a rain, so
// the person is told once.
struct RainClaim: Codable, Equatable {
    // start is when the rain starts.
    let start: Date
    // fire is when the alert shows.
    let fire: Date
    // by names the device that claimed it, "phone" or "watch".
    let by: String
}

// WatchPlaceChoice is what place the watch follows: its own location, the
// place the phone shows, or one of the phone's saved places.
enum WatchPlaceChoice: Codable, Equatable, Hashable {
    case here
    case phone
    case saved(SyncPlace)
}

// WatchSync packs and reads the payloads, and holds the rules both sides
// follow: which forecast the watch takes, when the phone spends its urgent
// complication pushes, and which device posts a rain alert.
enum WatchSync {
    // contextKey carries a PhoneContext.
    static let contextKey = "context"
    // forecastKey carries a ForecastPush.
    static let forecastKey = "forecast"
    // settingsKey carries SyncSettings from the watch.
    static let settingsKey = "settings"
    // claimKey carries a RainClaim.
    static let claimKey = "claim"
    // warningKey carries a WarningClaim.
    static let warningKey = "warnings"

    // phoneFreshFor is how long the phone's last word keeps the alerts the
    // phone's job. Past it the watch takes them over.
    static let phoneFreshFor: TimeInterval = 40 * 60

    // urgentGap is the least time between routine urgent pushes, which keeps
    // a day of them inside the budget of fifty.
    static let urgentGap: TimeInterval = 30 * 60

    // urgentReserve is the part of the budget kept for a change in the rain.
    static let urgentReserve = 6

    // pack encodes a payload as JSON under a key, the shape WatchConnectivity
    // carries.
    static func pack<T: Encodable>(_ value: T, as key: String) -> [String: Any] {
        guard let data = try? encoder.encode(value) else { return [:] }
        return [key: data]
    }

    // unpack decodes the payload under a key, nil when it is absent or does
    // not decode.
    static func unpack<T: Decodable>(_ type: T.Type, from dict: [String: Any], key: String) -> T? {
        guard let data = dict[key] as? Data else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    // encoder writes dates as ISO 8601, as the cache does.
    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    // decoder reads dates as ISO 8601.
    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    // trimmed keeps what the watch shows: the next day and a half of hours,
    // ten days, yesterday for last night's sunset, the nowcast, and the air
    // read, which keeps a push small.
    static func trimmed(_ fc: Forecast, now: Date) -> Forecast {
        Forecast(
            source: fc.source, location: fc.location, moon: fc.moon, yesterday: fc.yesterday, current: fc.current,
            minutely: fc.minutely,
            hourly: Array(fc.hourly.filter { $0.time.addingTimeInterval(3600) > now }.prefix(36)),
            daily: Array(fc.daily.prefix(10)), minutes: fc.minutes, air: fc.air)
    }

    // withExtras returns a forecast carrying the air read, the one it had
    // when the read is missing.
    static func withExtras(_ fc: Forecast, air: AirQuality?) -> Forecast {
        AirReads.attach(fc, air: air)
    }

    // addsExtras reports whether a forecast brings an air read the other
    // lacks or has an older one of.
    static func addsExtras(_ new: Forecast, to old: Forecast) -> Bool {
        if let a = new.air, a.time != old.air?.time { return true }
        return false
    }

    // takes reports whether the watch saves a pushed forecast over what it
    // has. A push for another place, or a later fetch, is taken. A push of
    // the same fetch is taken only when it brings an air read, since
    // the phone sends that after the forecast once they arrive. An older
    // fetch for the same place is not.
    static func takes(_ push: ForecastPush, cached: ForecastPush?) -> Bool {
        guard let cached, abs(cached.place.lat - push.place.lat) < 0.02,
              abs(cached.place.lon - push.place.lon) < 0.02 else { return true }
        if abs(cached.fetchedAt.timeIntervalSince(push.fetchedAt)) < 1 {
            return addsExtras(push.forecast, to: cached.forecast)
        }
        return push.fetchedAt > cached.fetchedAt
    }

    // accepts reports whether the watch takes a pushed forecast for the place
    // it follows: the phone's own location when it follows its own, the
    // phone's shown place when it follows the phone, and a saved place when
    // the push is for that place.
    static func accepts(_ push: SyncPlace, choice: WatchPlaceChoice) -> Bool {
        switch choice {
        case .here: push.isFix
        case .phone: true
        case .saved(let p): push.near(p)
        }
    }

    // newer picks the later edit of the settings, the local one on a tie.
    static func newer(_ local: SyncSettings, _ remote: SyncSettings) -> SyncSettings {
        remote.changedAt > local.changedAt ? remote : local
    }

    // rainKey sums up the next hour's rain to the five minutes, so a push is
    // urgent only when the rain's story changes.
    static func rainKey(_ fc: Forecast, now: Date) -> String {
        func five(_ d: Date) -> Int { Int(d.timeIntervalSince1970 / 300) }
        switch Nowcast.outlook(fc, now: now) {
        case .unknown: return "unknown"
        case .dry: return "dry"
        case .starts(let at, let stops): return "starts \(five(at)) \(stops.map { "\(five($0))" } ?? "-")"
        case .falling(let stops): return "falling \(stops.map { "\(five($0))" } ?? "-")"
        }
    }

    // urgentAllowed reports whether the phone spends one of the day's urgent
    // complication pushes. It needs a Skua complication on the active face and
    // budget left. A change in the rain may spend the reserve. A routine push
    // waits half an hour since the last and leaves the reserve alone. Other
    // pushes go the ordinary way and arrive when the watch next wakes.
    static func urgentAllowed(remaining: Int, complicationOn: Bool, lastUrgent: Date?,
                              rainChanged: Bool, now: Date) -> Bool {
        guard complicationOn, remaining > 0 else { return false }
        if rainChanged { return true }
        guard remaining > urgentReserve else { return false }
        guard let lastUrgent else { return true }
        return now.timeIntervalSince(lastUrgent) >= urgentGap
    }

    // watchDefers reports whether the watch leaves the rain alert to the
    // phone. The phone alerts for its own location, so the watch defers when
    // it follows the same spot, the phone's alerts are on, the system lets the
    // phone post them, and the phone was heard from recently, so its fetch, and
    // its alert, are current. When the phone goes quiet, is away, may not post,
    // or alerts somewhere else, the watch alerts.
    static func watchDefers(context: PhoneContext?, watchPlace: SyncPlace?, now: Date) -> Bool {
        guard let context, context.settings.rainAlerts, phonePosts(context), let shown = context.shown, shown.isFix,
              now.timeIntervalSince(context.sentAt) < phoneFreshFor else { return false }
        guard let watchPlace else { return true }
        return abs(watchPlace.lat - shown.lat) < 0.1 && abs(watchPlace.lon - shown.lon) < 0.1
    }

    // phonePosts reports whether the phone posts alerts at all: Skua's switch is
    // on there, and the system allows it or the phone does not say.
    private static func phonePosts(_ context: PhoneContext) -> Bool {
        context.settings.severeAlerts && context.mayPost != false
    }

    // holds reports whether the phone's claim on a rain alert still counts on
    // the watch. A phone that may not post never shows one due after it said so.
    static func holds(_ claim: RainClaim, context: PhoneContext?) -> Bool {
        guard let context, context.mayPost == false, claim.by == "phone" else { return true }
        return claim.fire <= context.sentAt
    }

    // watchDefersWarnings reports whether the watch leaves official warnings to
    // the phone. A forecast from the phone says nothing about its warnings, so
    // this needs a good check of its own, made lately and at the watch's own
    // spot. A warning's area can end between two people a few miles apart.
    static func watchDefersWarnings(context: PhoneContext?, watchPlace: SyncPlace, now: Date) -> Bool {
        guard let context, phonePosts(context), let checked = context.checked,
              now.timeIntervalSince(checked.at) < phoneFreshFor else { return false }
        return abs(watchPlace.lat - checked.lat) < 0.02 && abs(watchPlace.lon - checked.lon) < 0.02
    }

    // warnsFor reports whether the watch may post warnings for a place it
    // follows, when that place came from the phone: the phone is there, or the
    // watch has no location of its own. A saved place, or one being looked at on
    // the phone, is never posted for.
    static func warnsFor(_ place: SyncPlace, choice: WatchPlaceChoice, located: Bool) -> Bool {
        switch choice {
        case .here, .phone: place.isFix || !located
        case .saved: false
        }
    }
}
