import Foundation

// SharedPlace is a place as the app shares it with its widgets.
struct SharedPlace: Codable, Equatable, Hashable, Sendable {
    // name is the place's name.
    let name: String
    // lat is the latitude.
    let lat: Double
    // lon is the longitude.
    let lon: Double

    // id is the place's key in a widget's settings, e.g. "Miami|25.76|-80.19".
    var id: String { "\(name)|\(lat)|\(lon)" }

    // parse reads a key back into a place, nil when it is not one.
    static func parse(_ id: String) -> SharedPlace? {
        let parts = id.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let lat = Double(parts[1]), let lon = Double(parts[2]) else { return nil }
        return SharedPlace(name: parts[0], lat: lat, lon: lon)
    }
}

// WidgetPlaceChoice is the place a widget follows: the phone's own location,
// or one of the saved places.
enum WidgetPlaceChoice: Equatable, Sendable {
    case here
    case saved(SharedPlace)

    // hereID is the key for the phone's own location.
    static let hereID = "here"

    // id is the choice's key in a widget's settings.
    var id: String {
        switch self {
        case .here: Self.hereID
        case .saved(let p): p.id
        }
    }

    // parse reads a key back into a choice, the phone's own location for a
    // key that names no place.
    static func parse(_ id: String) -> WidgetPlaceChoice {
        SharedPlace.parse(id).map { .saved($0) } ?? .here
    }
}

// ResolvedPlace is where a widget's forecast is for.
struct ResolvedPlace: Equatable, Sendable {
    // name is the place's name.
    let name: String
    // lat is the latitude.
    let lat: Double
    // lon is the longitude.
    let lon: Double
    // here reports the phone's own location.
    let here: Bool
}

// WidgetPlaces keeps what the widgets need to know about places in the App
// Group, which the widgets can read and the app's own defaults are not: the
// saved places, and the phone's last own location.
enum WidgetPlaces {
    // placesKey stores the saved places.
    static let placesKey = "skua.widget.places"

    // fixKey stores the phone's last own location.
    static let fixKey = "skua.widget.fix"

    // share copies the saved places for the widgets.
    static func share(_ places: [SharedPlace]) {
        guard !TestRun.isOn else { return }
        SharedStore.defaults.set(try? JSONEncoder().encode(places), forKey: placesKey)
    }

    // saved reads the shared saved places.
    static func saved() -> [SharedPlace] {
        SharedStore.defaults.data(forKey: placesKey)
            .flatMap { try? JSONDecoder().decode([SharedPlace].self, from: $0) } ?? []
    }

    // recordFix keeps the phone's own location for widgets that follow it.
    static func recordFix(lat: Double, lon: Double, name: String) {
        guard !TestRun.isOn else { return }
        SharedStore.defaults.set(try? JSONEncoder().encode(SharedPlace(name: name, lat: lat, lon: lon)), forKey: fixKey)
    }

    // fix reads the phone's last own location, nil before the first.
    static func fix() -> SharedPlace? {
        SharedStore.defaults.data(forKey: fixKey).flatMap { try? JSONDecoder().decode(SharedPlace.self, from: $0) }
    }

    // watched is the place alerts are for: the phone's own location once it is
    // known, so looking up another city never moves them there, and otherwise
    // the place the app last showed. It is nil with neither, and then there is
    // nothing to check.
    static func watched(fix: SharedPlace?, last: (lat: Double, lon: Double, name: String, fix: Bool)?) -> ResolvedPlace? {
        if let last, last.fix { return ResolvedPlace(name: last.name, lat: last.lat, lon: last.lon, here: true) }
        if let fix { return ResolvedPlace(name: fix.name, lat: fix.lat, lon: fix.lon, here: true) }
        return last.map { ResolvedPlace(name: $0.name, lat: $0.lat, lon: $0.lon, here: false) }
    }

    // resolve picks where a widget's forecast is for. A saved place is
    // itself. The phone's own location is, in order: where the system says
    // the phone is now, named after the last fix when it is near it; the
    // last fix the app recorded; and the place the app last showed. It is nil
    // when there is none of these.
    static func resolve(_ choice: WidgetPlaceChoice, live: (lat: Double, lon: Double)?, fix: SharedPlace?,
                        last: (lat: Double, lon: Double, name: String)?) -> ResolvedPlace? {
        switch choice {
        case .saved(let p):
            return ResolvedPlace(name: p.name, lat: p.lat, lon: p.lon, here: false)
        case .here:
            if let live {
                let near = fix.map { abs($0.lat - live.lat) < 0.05 && abs($0.lon - live.lon) < 0.05 } ?? false
                return ResolvedPlace(name: near ? fix!.name : "My location", lat: live.lat, lon: live.lon, here: true)
            }
            if let fix { return ResolvedPlace(name: fix.name, lat: fix.lat, lon: fix.lon, here: true) }
            return last.map { ResolvedPlace(name: $0.name, lat: $0.lat, lon: $0.lon, here: true) }
        }
    }
}

// AppLink is a link into the phone app, from a widget, a control, or a Live
// Activity: show the phone's own location, show a place, open the radar, or
// open the forecast on whatever place it last showed.
enum AppLink: Equatable, Sendable {
    case here
    case place(SharedPlace)
    case radar
    case forecast

    // url is the link.
    var url: URL {
        var c = URLComponents()
        c.scheme = WatchRoute.scheme
        switch self {
        case .here: c.host = "here"
        case .radar: c.host = "radar"
        case .forecast: c.host = "forecast"
        case .place(let p):
            c.host = "place"
            c.queryItems = [URLQueryItem(name: "name", value: p.name), URLQueryItem(name: "lat", value: "\(p.lat)"),
                            URLQueryItem(name: "lon", value: "\(p.lon)")]
        }
        return c.url ?? URL(string: "skua://here")!
    }

    // parse reads a link back, nil when it is not one of these.
    static func parse(_ url: URL) -> AppLink? {
        guard url.scheme == WatchRoute.scheme else { return nil }
        switch url.host {
        case "here": return .here
        case "radar": return .radar
        case "forecast": return .forecast
        case "place":
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ k: String) -> String? { items.first { $0.name == k }?.value }
            guard let name = value("name"), let lat = value("lat").flatMap(Double.init),
                  let lon = value("lon").flatMap(Double.init) else { return nil }
            return .place(SharedPlace(name: name, lat: lat, lon: lon))
        default: return nil
        }
    }
}
