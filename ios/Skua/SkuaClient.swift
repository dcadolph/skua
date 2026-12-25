import CoreLocation
import Foundation
import SkuaCore

// SkuaClient calls the on-device SkuaCore aggregation library. It returns the
// same normalized shapes the app has always decoded, with no backend involved.
// SkuaCore's functions are plain C functions that report failure through a
// trailing NSError pointer, so each call checks that pointer and throws.
struct SkuaClient {
    // shared is the process-wide client, shared with widgets.
    static let shared = SkuaClient()

    // decoder handles the core's RFC 3339 timestamps.
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    // forecast returns the normalized forecast for a coordinate.
    func forecast(lat: Double, lon: Double) async throws -> Forecast {
        try await fetchedDecoded("forecast", lat, lon) { e in SkuacoreForecast(lat, lon, e) }
    }

    // history returns the last month of weather for a coordinate as the JSON the
    // voice reads its notebook facts from. It stays opaque to Swift.
    func history(lat: Double, lon: Double) async throws -> String {
        try await fetched("history", lat, lon) { e in SkuacoreHistory(lat, lon, e) }
    }

    // changes compares today in the shown forecast with yesterday's forecast.
    func changes(forecastJSON: String, previousJSON: String) async throws -> [ForecastChange] {
        try await call { e in SkuacoreChanges(forecastJSON, previousJSON, e) }
    }

    // correction phrases the biggest move since an earlier forecast from today,
    // named by since, or returns an empty string when nothing moved enough.
    func correction(forecastJSON: String, earlierJSON: String, since: String) async throws -> String {
        let units = imperialUnits() ? "imperial" : "metric"
        return try await raw { e in SkuacoreCorrection(forecastJSON, earlierJSON, since, units, e) }
    }

    // voice returns the skua's line in a voice, spoken in imperial or metric,
    // optionally weather-checking the user's next calendar event. It speaks from
    // the forecast the screen is showing and the history already fetched, and
    // makes no fetch of its own.
    func voice(forecast: Forecast, previous: String, history: String, level: String,
               eventTitle: String = "", eventWhen: String = "", eventEpoch: Int64 = 0) async throws -> Voice {
        let units = imperialUnits() ? "imperial" : "metric"
        let json = try Self.encode(forecast)
        return try await call { e in
            SkuacoreVoice(json, previous, history, level, units, eventTitle, eventWhen, eventEpoch, e)
        }
    }

    // encode writes a forecast as the RFC 3339 JSON the core reads.
    static func encode(_ forecast: Forecast) throws -> String {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return String(decoding: try enc.encode(forecast), as: UTF8.self)
    }

    // airQuality returns current air quality for a coordinate.
    func airQuality(lat: Double, lon: Double) async throws -> AirQuality {
        try await fetchedDecoded("air", lat, lon) { e in SkuacoreAirQuality(lat, lon, e) }
    }

    // alerts returns active weather alerts for a coordinate.
    func alerts(lat: Double, lon: Double) async throws -> Alerts {
        try await fetchedDecoded("alerts", lat, lon) { e in SkuacoreAlerts(lat, lon, e) }
    }

    // fieldNotesJSON returns Bonxie's field notes for the shown forecast,
    // history, and wildlife as the core's JSON, each with the hours it covers,
    // kept as is so event notes read the same list. Times are spoken in the
    // place's zone.
    func fieldNotesJSON(forecast: Forecast, history: String, wildlife: String, level: String) async throws -> String {
        let units = imperialUnits() ? "imperial" : "metric"
        let offset = PlaceClock.zone.secondsFromGMT()
        let json = try Self.encode(forecast)
        return try await raw { e in SkuacoreFieldNotes(json, history, wildlife, level, units, offset, e) }
    }

    // decodeNotes reads field notes JSON, an empty list when it is empty or
    // malformed.
    static func decodeNotes(_ json: String) -> [FieldNote] {
        (try? decoder.decode([FieldNote].self, from: Data(json.utf8))) ?? []
    }

    // eventNotes returns the wildlife notes from notesJSON that overlap an
    // outdoor event at the shown place, empty for an indoor event or one whose
    // known coordinate falls outside the reports' radius. Plan kind is empty
    // for a calendar event, and at is nil when the event's coordinate is unknown.
    func eventNotes(notesJSON: String, title: String, planKind: String, start: Date, end: Date,
                    at: CLLocationCoordinate2D?, place: CLLocationCoordinate2D) async throws -> [FieldNote] {
        let from = Int64(start.timeIntervalSince1970)
        let to = Int64(end.timeIntervalSince1970)
        return try await call { e in
            SkuacoreEventNotes(
                notesJSON, title, planKind, from, to, at != nil, at?.latitude ?? 0, at?.longitude ?? 0,
                place.latitude, place.longitude, e)
        }
    }

    // wildlifeJSON returns the wildlife reported near a coordinate as the core's
    // JSON, kept as is so the field notes read the same list, with the creature
    // of the day for the place's calendar date.
    func wildlifeJSON(lat: Double, lon: Double) async throws -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = PlaceClock.zone
        let d = cal.dateComponents([.year, .month, .day], from: Date())
        let date = String(format: "%04d-%02d-%02d", d.year ?? 2000, d.month ?? 1, d.day ?? 1)
        return try await fetched("wildlife", lat, lon) { e in SkuacoreWildlife(lat, lon, date, e) }
    }

    // decodeWildlife reads wildlife JSON, nil when it is empty or malformed.
    static func decodeWildlife(_ json: String) -> Wildlife? {
        try? decoder.decode(Wildlife.self, from: Data(json.utf8))
    }

    // alertsJSON returns active weather alerts for a coordinate as the core's
    // JSON, kept as is so the warning voice reads the exact end times.
    func alertsJSON(lat: Double, lon: Double) async throws -> String {
        try await fetched("alerts", lat, lon) { e in SkuacoreAlerts(lat, lon, e) }
    }

    // decodeAlerts reads alerts JSON, an empty set when it is empty or malformed.
    static func decodeAlerts(_ json: String) -> [WeatherAlert] {
        (try? decoder.decode(Alerts.self, from: Data(json.utf8)))?.alerts ?? []
    }

    // readsAlerts reports whether JSON is an alert set, an empty one included.
    static func readsAlerts(_ json: String) -> Bool {
        (try? decoder.decode(Alerts.self, from: Data(json.utf8))) != nil
    }

    // standingAlerts drops the alerts that have ended from alerts JSON and keeps
    // the rest as the core wrote them.
    static func standingAlerts(_ json: String, now: Date) -> String {
        let read = decodeAlerts(json)
        guard read.contains(where: { !$0.stands(at: now) }),
              let whole = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let list = whole["alerts"] as? [Any], list.count == read.count
        else { return json }
        let left = zip(list, read).filter { $0.1.stands(at: now) }.map(\.0)
        guard let data = try? JSONSerialization.data(withJSONObject: ["alerts": left]) else { return json }
        return String(decoding: data, as: UTF8.self)
    }

    // warningVoice returns the flat line for the most severe active warning,
    // nil when no warning is active. The end time is spoken in the place's zone.
    func warningVoice(alertsJSON: String) async throws -> Voice? {
        guard !alertsJSON.isEmpty else { return nil }
        let offset = PlaceClock.zone.secondsFromGMT()
        let json = try await raw { e in SkuacoreWarningVoice(alertsJSON, offset, e) }
        guard !json.isEmpty else { return nil }
        return try Self.decoder.decode(Voice.self, from: Data(json.utf8))
    }

    // radar returns the radar frame index.
    func radar() async throws -> Radar {
        try await fetchedDecoded("radar", 0, 0) { e in SkuacoreRadar(e) }
    }

    // tides returns high and low water for the nearest coast to a coordinate.
    func tides(lat: Double, lon: Double) async throws -> Tides {
        try await fetchedDecoded("tides", lat, lon) { e in SkuacoreTides(lat, lon, e) }
    }

    // lightning returns near-term storm and strike risk for a coordinate.
    func lightning(lat: Double, lon: Double) async throws -> Lightning {
        try await fetchedDecoded("lightning", lat, lon) { e in SkuacoreLightning(lat, lon, e) }
    }

    // aurora returns the planetary Kp index and whether the northern lights are
    // likely visible from the coordinate.
    func aurora(lat: Double, lon: Double) async throws -> Aurora {
        try await fetchedDecoded("aurora", lat, lon) { e in SkuacoreAurora(lat, lon, e) }
    }

    // marine returns the coastal sea state for a coordinate.
    func marine(lat: Double, lon: Double) async throws -> Marine {
        try await fetchedDecoded("marine", lat, lon) { e in SkuacoreMarine(lat, lon, e) }
    }

    // fact returns a "this day in history" note for the given month and day.
    func fact(month: Int, day: Int) async throws -> Fact {
        try await fetchedDecoded("fact", Double(month), Double(day)) { e in SkuacoreFact(month, day, e) }
    }

    // fetched runs a core call that reaches the network. In a debug capture given
    // -SkuaShotFixture, it replays the reply saved for that call, or saves the
    // live reply first, so every shot of one shoot shows the same day.
    private func fetched(_ key: String, _ lat: Double, _ lon: Double,
                         _ body: @escaping (NSErrorPointer) -> String) async throws -> String {
        #if DEBUG
        if let url = ShotFixture.file(String(format: "%@-%.2f,%.2f", key, lat, lon)) {
            if let saved = try? String(contentsOf: url, encoding: .utf8) { return saved }
            let json = try await raw(body)
            try? json.write(to: url, atomically: true, encoding: .utf8)
            return json
        }
        #endif
        return try await raw(body)
    }

    // fetchedDecoded runs fetched and decodes the returned JSON.
    private func fetchedDecoded<T: Decodable>(_ key: String, _ lat: Double, _ lon: Double,
                                              _ body: @escaping (NSErrorPointer) -> String) async throws -> T {
        let json = try await fetched(key, lat, lon, body)
        return try Self.decoder.decode(T.self, from: Data(json.utf8))
    }

    // call runs a Skuacore function off the main thread, surfaces its NSError as
    // a thrown error, and decodes the returned JSON.
    private func call<T: Decodable>(_ body: @escaping (NSErrorPointer) -> String) async throws -> T {
        let json = try await raw(body)
        return try Self.decoder.decode(T.self, from: Data(json.utf8))
    }

    // raw runs a Skuacore function off the main thread and returns its JSON as is.
    private func raw(_ body: @escaping (NSErrorPointer) -> String) async throws -> String {
        try await Task.detached(priority: .userInitiated) { () throws -> String in
            var err: NSError?
            let json = body(&err)
            if let err { throw err }
            return json
        }.value
    }
}

#if DEBUG
// ShotFixture is the saved day a debug capture replays: a folder in the app's
// temporary folder named by -SkuaShotFixture, holding one core reply per fetch
// and, optionally, events.json with the capture's sample calendar.
enum ShotFixture {
    // dir is the fixture folder, nil outside a fixture capture.
    static var dir: URL? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-SkuaShotFixture"), i + 1 < args.count else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("skua-fixture-" + args[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // file is where the reply saved under name lives, nil outside a fixture capture.
    static func file(_ name: String) -> URL? {
        dir?.appendingPathComponent(name + ".json")
    }
}
#endif
