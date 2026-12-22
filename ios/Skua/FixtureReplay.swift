#if DEBUG
import Foundation

// FixtureReplay replays a recorded forecast as of the moment it was recorded,
// for debug captures. It moves every date in the recording by the same
// amount, except the day markers, so the observation reads as just made, or
// as made some seconds ago with -SkuaFixtureOffset, and every gap between
// times stays exactly as WeatherKit gave it. Clock times on screen move by
// that amount too, unless the capture passes -SkuaFixtureShift with a set
// number of seconds and runs in a time zone that much behind the recording's,
// which puts every clock time back where it was recorded. It runs only when
// a capture passes -SkuaFixtureReplay.
enum FixtureReplay {
    // isOn reports whether this launch replays at the recorded moment.
    static var isOn: Bool {
        ProcessInfo.processInfo.arguments.contains("-SkuaFixtureReplay")
    }

    // offset is how long after the recording the replay stands, from
    // -SkuaFixtureOffset in seconds, zero by default.
    static var offset: TimeInterval {
        UserDefaults.standard.double(forKey: "SkuaFixtureOffset")
    }

    // shift is the set number of seconds to move the recording by, from
    // -SkuaFixtureShift, nil when the move follows the clock.
    static var shift: TimeInterval? {
        UserDefaults.standard.object(forKey: "SkuaFixtureShift") == nil
            ? nil : UserDefaults.standard.double(forKey: "SkuaFixtureShift")
    }

    // shifted returns the recording with every date moved by by seconds, or,
    // when by is nil, so its observation time lands offset seconds before now.
    // It returns the data unchanged when it does not parse.
    static func shifted(_ data: Data, now: Date = Date(), by: TimeInterval? = shift) -> Data {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let fc = try? dec.decode(Forecast.self, from: data),
              let json = try? JSONSerialization.jsonObject(with: data) else { return data }
        let delta = by ?? (now.timeIntervalSince(fc.current.time) - offset).rounded()
        let moved = move(json, by: delta)
        return (try? JSONSerialization.data(withJSONObject: moved)) ?? data
    }

    // move walks a JSON value and moves each ISO 8601 date string. A day's
    // "date" names a calendar day by its local midnight, so it moves by the
    // nearest whole number of days instead, which keeps it on a midnight and
    // keeps each hour filed under its own day.
    private static func move(_ v: Any, by delta: TimeInterval) -> Any {
        switch v {
        case let d as [String: Any]:
            var out = d.mapValues { move($0, by: delta) }
            if d["sunrise"] != nil, let day = d["date"] {
                out["date"] = move(day, by: (delta / 86_400).rounded() * 86_400)
            }
            return out
        case let a as [Any]: return a.map { move($0, by: delta) }
        case let s as String:
            guard s.count >= 20, let date = iso.date(from: s) else { return s }
            return iso.string(from: date.addingTimeInterval(delta))
        default: return v
        }
    }

    // iso reads and writes the dates as the encoder does.
    nonisolated(unsafe) private static let iso = ISO8601DateFormatter()
}
#endif
