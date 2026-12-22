import Foundation

// SharedStore is the App Group defaults the app and its widgets both read, so a
// widget shows the same place and backend the app last used.
enum SharedStore {
    // suiteName is the shared App Group container.
    static let suiteName = "group.com.dcadolph.skuaweather"

    // defaults is the shared suite, falling back to standard when unavailable.
    static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    // saveLocation records the last shown place for the widget to pick up.
    static func saveLocation(lat: Double, lon: Double, name: String, fix: Bool) {
        guard !TestRun.isOn else { return }
        let d = defaults
        d.set(lat, forKey: "skua.lastLat")
        d.set(lon, forKey: "skua.lastLon")
        d.set(name, forKey: "skua.lastName")
        d.set(fix, forKey: "skua.lastFix")
    }

    // lastLocation reads the last shown place and whether it was the GPS fix,
    // defaulting to Austin when unset.
    static func lastLocation() -> (lat: Double, lon: Double, name: String, fix: Bool) {
        let d = defaults
        let lat = d.double(forKey: "skua.lastLat")
        let lon = d.double(forKey: "skua.lastLon")
        if lat == 0 && lon == 0 { return (30.27, -97.74, "Austin", false) }
        return (lat, lon, d.string(forKey: "skua.lastName") ?? "Weather", d.bool(forKey: "skua.lastFix"))
    }

    // shareUnits copies the phone's units setting to the App Group, where
    // its widgets read it.
    static func shareUnits() {
        guard !TestRun.isOn, let v = UserDefaults.standard.object(forKey: "skua.imperial") as? Bool else { return }
        defaults.set(v, forKey: "skua.imperial")
    }

    // apiBase reads the backend base URL, defaulting to the dev Mac.
    static func apiBase() -> String {
        defaults.string(forKey: "skua.api") ?? "http://192.168.163.219:8090"
    }
}
