import Foundation

// WatchCache keeps the watch's last forecast in the App Group container, so the
// app opens on it at once and the complications reuse it instead of each
// calling WeatherKit on their own.
enum WatchCache {
    // fileName is the cache file inside the App Group container.
    private static let fileName = "watch-forecast.json"

    // fixtureKey is the debug flag that keeps the complications on the cached
    // fixture instead of fetching, set while the app runs with -SkuaWatchFixture.
    static let fixtureKey = "skua.watch.fixture"

    // placedKey records that the watch app has found a place to look.
    private static let placedKey = "skua.watch.placed"

    // hasPlace reports whether the watch app has found a place to look, so the
    // complications can say what to do when it has not.
    static var hasPlace: Bool {
        get { SharedStore.defaults.bool(forKey: placedKey) }
        set { SharedStore.defaults.set(newValue, forKey: placedKey) }
    }

    // freshFor is how long a cached forecast serves before a refetch.
    static let freshFor: TimeInterval = 15 * 60

    // staleAfter is the data age past which every surface shows how old it is.
    static let staleAfter: TimeInterval = 30 * 60

    // Stored is one cached forecast with where and when it was fetched.
    struct Stored: Codable {
        // forecast is the cached forecast.
        let forecast: Forecast
        // fetchedAt is when the watch fetched it.
        let fetchedAt: Date
        // place is the place's name, empty when the geocoder had none.
        let place: String
        // zone is the place's time zone identifier.
        let zone: String
        // lat is the latitude the forecast is for.
        let lat: Double
        // lon is the longitude the forecast is for.
        let lon: Double
        // own reports whether the watch may post warnings for this place, by
        // WatchSync.warnsFor, nil in a cache from before it did.
        var own: Bool? = nil
    }

    // url is the cache file, nil when the App Group is unavailable.
    private static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedStore.suiteName)?
            .appendingPathComponent(fileName)
    }

    // save writes the forecast to the cache.
    static func save(_ stored: Stored) {
        guard let url else { return }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(stored) {
            try? data.write(to: url, options: .atomic)
        }
    }

    // load reads the cached forecast, nil when there is none.
    static func load() -> Stored? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(Stored.self, from: data)
    }

    // fixtureOn reports whether a debug capture pinned the cache to a fixture.
    static var fixtureOn: Bool {
        #if DEBUG
        return SharedStore.defaults.bool(forKey: fixtureKey)
        #else
        return false
        #endif
    }

    // current returns a forecast for a complication: the cache while it is
    // fresh, else a new WeatherKit fetch for the cached place, saved for the
    // others, else the stale cache when the fetch fails. It is nil until the
    // watch app has cached a first forecast.
    static func current(now: Date = Date()) async -> Stored? {
        let cached = load()
        if let cached, fixtureOn || now.timeIntervalSince(cached.fetchedAt) < freshFor {
            return cached
        }
        // With no cache the watch app has not found a place yet. The
        // complications wait for it rather than guess one.
        guard let cached else { return nil }
        let lat = cached.lat
        let lon = cached.lon
        guard let got = try? await WeatherKitProvider.forecast(lat: lat, lon: lon) else { return cached }
        let fc = AirReads.carry(into: got, from: cached.forecast, near: true, now: now)
        let stored = Stored(
            forecast: fc, fetchedAt: now, place: cached.place,
            zone: cached.zone, lat: lat, lon: lon, own: cached.own)
        save(stored)
        return stored
    }

    // covers reports whether a cached forecast's warnings hold at a point, about
    // two kilometers around its own.
    static func covers(_ stored: Stored, _ lat: Double, _ lon: Double) -> Bool {
        abs(stored.lat - lat) < 0.02 && abs(stored.lon - lon) < 0.02
    }

    // age is how old a forecast's data is: the time since its observation.
    static func age(_ fc: Forecast, now: Date = Date()) -> TimeInterval {
        now.timeIntervalSince(fc.current.time)
    }

    // ageLabel renders a data age compactly, like "45m" or "3h".
    static func ageLabel(_ age: TimeInterval) -> String {
        let mins = max(0, Int(age / 60))
        if mins < 60 { return "\(mins)m" }
        if mins < 48 * 60 { return "\(mins / 60)h" }
        return "\(mins / 1440)d"
    }
}

// WatchKinds names the watch widget kinds, shared by the app and the extension.
enum WatchKinds {
    // now is the temperature and sky complication.
    static let now = "SkuaNow"
    // rain is the next-hour rain complication.
    static let rain = "SkuaRain"
    // best is the flight plan's best hour complication.
    static let best = "SkuaBestHour"
    // uv is the UV index complication.
    static let uv = "SkuaUV"
    // wind is the wind complication.
    static let wind = "SkuaWind"
    // rainStack is the Smart Stack rain widget.
    static let rainStack = "SkuaRainStack"
    // custom is the complication the person sets up.
    static let custom = "SkuaCustom"
    // tempChart is the hourly temperature chart.
    static let tempChart = "SkuaTempChart"
    // rainChance is the chance of rain chart.
    static let rainChance = "SkuaRainChance"
    // sun is the sunrise and sunset complication.
    static let sun = "SkuaSun"
    // highLow is the day's high and low gauge.
    static let highLow = "SkuaHighLow"
    // feels is the feels-like temperature.
    static let feels = "SkuaFeelsLike"
    // humidity is the humidity gauge.
    static let humidity = "SkuaHumidity"
    // moon is the moon phase.
    static let moon = "SkuaMoon"
    // bonxie is Bonxie dressed for the hour.
    static let bonxie = "SkuaBonxie"
    // air is the air quality complication.
    static let air = "SkuaAir"
    // ring is the circular design complication.
    static let ring = "SkuaRing"
    // cornerGauge is the corner design complication.
    static let cornerGauge = "SkuaCornerGauge"
    // gauges is the rectangular design complication.
    static let gauges = "SkuaGauges"
    // line is the inline design complication.
    static let line = "SkuaLine"

    // designs are the kinds that draw a design, reloaded when the saved
    // designs change.
    static let designs = [ring, cornerGauge, gauges, line]

    // relevant are the kinds that rise in the Smart Stack, whose relevance
    // is recomputed after each new forecast.
    static let relevant = [rain, rainStack, uv, sun, highLow, tempChart, gauges, air]
}
