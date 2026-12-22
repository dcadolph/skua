#if DEBUG
import AppKit
import CoreLocation
import Foundation

// RainScan looks for a real place where rain starts within the hour, so the
// countdown complication, the next-hour page, and the rain alert can be shown
// from a live recording rather than a made-up one. It runs only in a debug
// build launched with -SkuaRainScan, reads no saved place, posts nothing, and
// quits when done. It checks a spread of cities where WeatherKit carries a
// minute nowcast, then rings of points around the ones with rain nearby, since
// rain about to start sits at the edge of rain already falling. Every hit is
// saved as <name>.json, the forecast as WeatherKit returned it, beside
// <name>.meta.json with the place, its zone, and when it was recorded, in
// skua-rainscan in the app's temporary folder. scan.log lists every place
// checked and what its nowcast said.
enum RainScan {
    // isOn reports whether this launch is a rain scan.
    static var isOn: Bool {
        ProcessInfo.processInfo.arguments.contains("-SkuaRainScan")
    }

    // Meta is what a recording needs beside the forecast to be replayed.
    struct Meta: Codable {
        // name is the place's name from the geocoder, or its coordinate.
        let name: String
        // zone is the place's time zone identifier.
        let zone: String
        // lat is the latitude scanned.
        let lat: Double
        // lon is the longitude scanned.
        let lon: Double
        // recordedAt is when the forecast was fetched.
        let recordedAt: Date
        // startsAt is when the nowcast showed the rain starting.
        let startsAt: Date
    }

    // Spot is one place to check.
    private struct Spot {
        let name: String
        let lat: Double
        let lon: Double
    }

    // cities are places in regions where WeatherKit carries a minute nowcast.
    private static let cities: [Spot] = [
        ("Seattle", 47.61, -122.33), ("Portland", 45.52, -122.68), ("San Francisco", 37.77, -122.42),
        ("Los Angeles", 34.05, -118.24), ("San Diego", 32.72, -117.16), ("Phoenix", 33.45, -112.07),
        ("Denver", 39.74, -104.99), ("Salt Lake City", 40.76, -111.89), ("Boise", 43.62, -116.20),
        ("Austin", 30.27, -97.74), ("Houston", 29.76, -95.37), ("Dallas", 32.78, -96.80),
        ("New Orleans", 29.95, -90.07), ("Miami", 25.76, -80.19), ("Tampa", 27.95, -82.46),
        ("Orlando", 28.54, -81.38), ("Jacksonville", 30.33, -81.66), ("Atlanta", 33.75, -84.39),
        ("Charlotte", 35.23, -80.84), ("Nashville", 36.16, -86.78), ("Memphis", 35.15, -90.05),
        ("St. Louis", 38.63, -90.20), ("Chicago", 41.88, -87.63), ("Detroit", 42.33, -83.05),
        ("Minneapolis", 44.98, -93.27), ("Kansas City", 39.10, -94.58), ("Oklahoma City", 35.47, -97.52),
        ("Cleveland", 41.50, -81.69), ("Pittsburgh", 40.44, -79.99), ("Washington", 38.91, -77.04),
        ("Philadelphia", 39.95, -75.17), ("New York", 40.71, -74.01), ("Boston", 42.36, -71.06),
        ("Buffalo", 42.89, -78.88), ("Portland ME", 43.66, -70.26), ("Anchorage", 61.22, -149.90),
        ("Honolulu", 21.31, -157.86), ("Hilo", 19.71, -155.09), ("Juneau", 58.30, -134.42),
        ("Vancouver", 49.28, -123.12), ("Calgary", 51.05, -114.07), ("Toronto", 43.65, -79.38),
        ("Montreal", 45.50, -73.57), ("Halifax", 44.65, -63.58), ("St. John's", 47.56, -52.71),
        ("London", 51.51, -0.13), ("Manchester", 53.48, -2.24), ("Glasgow", 55.86, -4.25),
        ("Cardiff", 51.48, -3.18), ("Belfast", 54.60, -5.93), ("Dublin", 53.35, -6.26),
        ("Cork", 51.90, -8.47), ("Galway", 53.27, -9.05), ("Plymouth", 50.38, -4.14),
        ("Aberdeen", 57.15, -2.09), ("Paris", 48.86, 2.35), ("Brest", 48.39, -4.49),
        ("Amsterdam", 52.37, 4.90), ("Brussels", 50.85, 4.35), ("Berlin", 52.52, 13.40),
        ("Hamburg", 53.55, 9.99), ("Munich", 48.14, 11.58), ("Madrid", 40.42, -3.70),
        ("Bilbao", 43.26, -2.93), ("Rome", 41.90, 12.50), ("Milan", 45.46, 9.19),
        ("Oslo", 59.91, 10.75), ("Bergen", 60.39, 5.32), ("Copenhagen", 55.68, 12.57),
        ("Stockholm", 59.33, 18.07), ("Tokyo", 35.68, 139.69), ("Osaka", 34.69, 135.50),
        ("Sapporo", 43.06, 141.35), ("Sendai", 38.27, 140.87), ("Niigata", 37.92, 139.04),
        ("Kanazawa", 36.56, 136.66), ("Hiroshima", 34.39, 132.46), ("Fukuoka", 33.59, 130.40),
        ("Kagoshima", 31.60, 130.56), ("Naha", 26.21, 127.68), ("Sydney", -33.87, 151.21),
        ("Brisbane", -27.47, 153.03), ("Cairns", -16.92, 145.77), ("Darwin", -12.46, 130.84),
        ("Perth", -31.95, 115.86), ("Adelaide", -34.93, 138.60), ("Melbourne", -37.81, 144.96),
        ("Hobart", -42.88, 147.33), ("Townsville", -19.26, 146.82), ("Auckland", -36.85, 174.76),
    ].map { Spot(name: $0.0, lat: $0.1, lon: $0.2) }

    // dir is the scan's output folder in the app's temporary folder.
    static var dir: URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("skua-rainscan")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    // minLead is the least time before the start a hit must leave, so a
    // replay has a countdown worth showing.
    private static let minLead: TimeInterval = 8 * 60

    // run scans, saves every hit, writes the log, and quits.
    @MainActor
    static func run() {
        NSApp.setActivationPolicy(.prohibited)
        TestRun.isOn = true
        Task {
            var log: [String] = ["scan started \(Date().formatted(.iso8601))"]
            var hits = 0
            var near: [Spot] = []
            for spot in cities {
                let (line, hit, wet) = await check(spot)
                log.append(line)
                if hit { hits += 1 }
                if wet { near.append(spot) }
            }
            let rings = near.prefix(24).flatMap(ring)
            log.append("ring pass: \(rings.count) points around \(min(near.count, 24)) wet places")
            for spot in rings where hits < 6 {
                let (line, hit, _) = await check(spot)
                log.append(line)
                if hit { hits += 1 }
            }
            log.append("scan done \(Date().formatted(.iso8601)), \(hits) hit(s)")
            try? log.joined(separator: "\n").write(to: dir.appendingPathComponent("scan.log"), atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }

    // ring is eight points around a spot at two distances, about 25 and 50
    // kilometers, for the rain edge.
    private static func ring(_ s: Spot) -> [Spot] {
        [0.25, 0.5].flatMap { r in
            (0..<8).map { i -> Spot in
                let a = Double(i) * .pi / 4
                return Spot(name: "\(s.name) ring", lat: s.lat + r * sin(a), lon: s.lon + r * cos(a) / max(0.3, cos(s.lat * .pi / 180)))
            }
        }
    }

    // check fetches one place and reads its nowcast. It returns the log line,
    // whether rain starts within the hour with a lead worth showing, and
    // whether rain is near: falling now, starting later, or likely within
    // three hours.
    private static func check(_ s: Spot) async -> (String, Bool, Bool) {
        let label = String(format: "%@ %.2f,%.2f", s.name, s.lat, s.lon)
        let fc: Forecast
        do {
            fc = try await WeatherKitProvider.forecast(lat: s.lat, lon: s.lon)
        } catch {
            return ("\(label): error \(error)", false, false)
        }
        let now = Date()
        let outlook = Nowcast.outlook(fc, now: now)
        let soonWet = fc.hourly.prefix(3).contains { $0.precipProb >= 40 || $0.precipMM >= 0.3 }
        let minutes = fc.minutes?.count ?? 0
        switch outlook {
        case .starts(let at, _):
            let lead = at.timeIntervalSince(now)
            guard lead >= minLead else {
                return ("\(label): starts in \(Int(lead / 60)) min, too soon (minutes \(minutes))", false, true)
            }
            await save(fc, spot: s, start: at, now: now)
            return ("\(label): HIT, starts in \(Int(lead / 60)) min (minutes \(minutes))", true, true)
        case .falling:
            return ("\(label): falling now (minutes \(minutes))", false, true)
        case .dry:
            return ("\(label): dry (minutes \(minutes))", false, soonWet)
        case .unknown:
            return ("\(label): no nowcast", false, soonWet)
        }
    }

    // save writes a hit's forecast and meta, named by place and time.
    private static func save(_ fc: Forecast, spot: Spot, start: Date, now: Date) async {
        let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: spot.lat, longitude: spot.lon)).first
        let name = mark?.locality ?? mark?.name ?? spot.name.replacingOccurrences(of: " ring", with: "")
        let meta = Meta(name: name, zone: mark?.timeZone?.identifier ?? "", lat: spot.lat, lon: spot.lon,
                        recordedAt: now, startsAt: start)
        let stem = String(format: "hit-%@-%.2f,%.2f", Int(now.timeIntervalSince1970).description, spot.lat, spot.lon)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        if let json = try? SkuaClient.encode(fc) {
            try? json.write(to: dir.appendingPathComponent(stem + ".json"), atomically: true, encoding: .utf8)
        }
        if let data = try? enc.encode(meta) {
            try? data.write(to: dir.appendingPathComponent(stem + ".meta.json"))
        }
    }
}
#endif
