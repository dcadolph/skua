import Foundation

// CaptureRun marks a debug run launched to take pictures, which raises no
// questions and shows none of Skua's own.
enum CaptureRun {
    // isOn reports whether this launch is a capture.
    static let isOn: Bool = {
        #if DEBUG
        let flags: Set = ["-SkuaQuiet", "-SkuaShotFixture", "-SkuaSnapshot", "-SkuaWindowShot", "-SkuaRainScan"]
        return !flags.isDisjoint(with: ProcessInfo.processInfo.arguments)
        #else
        return false
        #endif
    }()
}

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
    // nil when no place was ever shown. A debug capture with none gets Austin.
    static func lastLocation() -> (lat: Double, lon: Double, name: String, fix: Bool)? {
        let d = defaults
        guard d.object(forKey: "skua.lastLat") != nil, d.object(forKey: "skua.lastLon") != nil else {
            return CaptureRun.isOn ? (30.27, -97.74, "Austin", false) : nil
        }
        return (d.double(forKey: "skua.lastLat"), d.double(forKey: "skua.lastLon"),
                d.string(forKey: "skua.lastName") ?? "Weather", d.bool(forKey: "skua.lastFix"))
    }

    // shareUnits copies the phone's units setting to the App Group, where
    // its widgets read it.
    static func shareUnits() {
        guard !TestRun.isOn, let v = UserDefaults.standard.object(forKey: "skua.imperial") as? Bool else { return }
        defaults.set(v, forKey: "skua.imperial")
    }
}
