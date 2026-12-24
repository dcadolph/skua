import Foundation

// RainLog records what Skua says about the next hour of rain, with the
// nearest airport's weather reports, so its calls can be scored later against
// the rain that fell. A launch agent starts the app with -SkuaRainLog every
// ten minutes. That run opens no window, appends one line to the log in the
// App Group container, and exits.
enum RainLog {
    // flag is the launch argument that asks for one record.
    static let flag = "-SkuaRainLog"

    // wanted reports whether this launch is a record run.
    static var wanted: Bool { CommandLine.arguments.contains(flag) }

    // searchDegrees is how far around the place, in degrees of latitude and
    // longitude, the nearest station is looked for.
    static let searchDegrees = 0.5

    // reportHours is how many hours of a station's reports each record keeps,
    // enough to overlap the next record's with room for a missed run.
    static let reportHours = 2

    // Entry is one line of the log.
    struct Entry: Codable {
        // at is when the call was made.
        let at: Date
        // lat and lon are the place the call is for.
        let lat: Double
        let lon: Double
        // place is the place's name.
        let place: String
        // outlook is the call: dry, starts, falling, or unknown.
        let outlook: String
        // start is when a coming rain starts.
        var start: Date?
        // stop is when the rain stops, when the nowcast shows it.
        var stop: Date?
        // through is how far a dry call reaches.
        var through: Date?
        // said is the call as the app words it, e.g. "Rain in 20 min".
        var said: String?
        // kind is Rain, Snow, Sleet, or Hail.
        var kind: String?
        // condition and observed are the current conditions the call read.
        var condition: String?
        var observed: Date?
        // precipMM is the current precipitation rate the call read.
        var precipMM: Double?
        // minutes is the minute nowcast the call came from.
        var minutes: [MinutePoint]?
        // station is the nearest airport and its recent reports.
        var station: Station?
        // error says what failed when there is no call.
        var error: String?
    }

    // Station is an airport weather station with its raw METAR reports.
    struct Station: Codable {
        let id: String
        let lat: Double
        let lon: Double
        // km is how far the station is from the place.
        let km: Double
        // reports are the station's raw reports, newest first.
        let reports: [String]
    }

    // runAndExit makes one record and exits, never starting the app's UI.
    static func runAndExit() -> Never {
        Task.detached {
            let ok = await record()
            exit(ok ? 0 : 1)
        }
        dispatchMain()
    }

    // record fetches the forecast and the station reports and appends the
    // entry. It reports whether the call was made.
    static func record(now: Date = Date()) async -> Bool {
        guard let place = SharedStore.lastLocation() else {
            FileHandle.standardError.write(Data("rain log: no place chosen yet\n".utf8))
            return false
        }
        var entry: Entry
        do {
            let fc = try await WeatherKitProvider.forecast(lat: place.lat, lon: place.lon)
            entry = call(fc, lat: place.lat, lon: place.lon, place: place.name, now: now)
        } catch {
            entry = Entry(at: now, lat: place.lat, lon: place.lon, place: place.name, outlook: "unknown")
            entry.error = "forecast: \(error.localizedDescription)"
        }
        do {
            entry.station = try await station(lat: place.lat, lon: place.lon)
        } catch {
            entry.error = [entry.error, "station: \(error.localizedDescription)"].compactMap { $0 }.joined(separator: "; ")
        }
        do {
            try append(entry)
        } catch {
            FileHandle.standardError.write(Data("rain log: \(error.localizedDescription)\n".utf8))
            return false
        }
        return entry.error == nil
    }

    // call turns a forecast into the call Skua makes from it.
    static func call(_ fc: Forecast, lat: Double, lon: Double, place: String, now: Date) -> Entry {
        var e: Entry
        switch Nowcast.outlook(fc, now: now) {
        case .unknown:
            e = Entry(at: now, lat: lat, lon: lon, place: place, outlook: "unknown")
        case .dry(let through):
            e = Entry(at: now, lat: lat, lon: lon, place: place, outlook: "dry")
            e.through = through
        case .starts(let at, let stops):
            e = Entry(at: now, lat: lat, lon: lon, place: place, outlook: "starts")
            e.start = at
            e.stop = stops
        case .falling(let stops):
            e = Entry(at: now, lat: lat, lon: lon, place: place, outlook: "falling")
            e.stop = stops
        }
        e.said = Nowcast.short(fc, now: now)
        e.kind = Nowcast.tag(fc, now: now)
        e.condition = fc.current.condition
        e.observed = fc.current.time
        e.precipMM = fc.current.precipMM
        e.minutes = fc.minutes
        return e
    }

    // metar is one report from the Aviation Weather Center's data API.
    private struct Metar: Decodable {
        let icaoId: String
        let lat: Double
        let lon: Double
        let obsTime: Double
        let rawOb: String
    }

    // station fetches the recent reports around a place and keeps the
    // nearest station's, nil when none reported.
    static func station(lat: Double, lon: Double) async throws -> Station? {
        let d = searchDegrees
        let box = [lat - d, lon - d, lat + d, lon + d].map { String(format: "%.2f", $0) }.joined(separator: ",")
        var url = URLComponents(string: "https://aviationweather.gov/api/data/metar")!
        url.queryItems = [
            URLQueryItem(name: "bbox", value: box),
            URLQueryItem(name: "hours", value: String(reportHours)),
            URLQueryItem(name: "format", value: "json"),
        ]
        let (data, resp) = try await URLSession.shared.data(from: url.url!)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        let all = data.isEmpty ? [] : try JSONDecoder().decode([Metar].self, from: data)
        return nearest(all, lat: lat, lon: lon)
    }

    // nearest picks the closest station and its reports, newest first.
    private static func nearest(_ all: [Metar], lat: Double, lon: Double) -> Station? {
        guard let near = all.min(by: { km($0.lat, $0.lon, lat, lon) < km($1.lat, $1.lon, lat, lon) }) else {
            return nil
        }
        let reports = all.filter { $0.icaoId == near.icaoId }.sorted { $0.obsTime > $1.obsTime }.map(\.rawOb)
        let dist = (km(near.lat, near.lon, lat, lon) * 10).rounded() / 10
        return Station(id: near.icaoId, lat: near.lat, lon: near.lon, km: dist, reports: reports)
    }

    // km is the great-circle distance between two points.
    static func km(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6371.0
        let p1 = lat1 * .pi / 180, p2 = lat2 * .pi / 180
        let dp = p2 - p1, dl = (lon2 - lon1) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }

    // file is the log in the App Group container, shared with nothing else.
    static func file() throws -> URL {
        guard let root = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedStore.suiteName) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let dir = root.appendingPathComponent("RainLog", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("calls.jsonl")
    }

    // append writes the entry as one JSON line.
    static func append(_ entry: Entry) throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var line = try enc.encode(entry)
        line.append(0x0A)
        let url = try file()
        if !FileManager.default.fileExists(atPath: url.path) {
            try line.write(to: url)
            return
        }
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        try h.seekToEnd()
        try h.write(contentsOf: line)
    }
}
