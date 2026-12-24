import Foundation
#if os(iOS)
import WidgetKit
#endif

// ControlSnapshot is what the Control Center weather control shows: the
// temperature and sky at the place Skua last showed. The app writes it to the
// App Group after each fetch, and the control reads it, since a control has
// no time to fetch a forecast of its own.
struct ControlSnapshot: Codable, Equatable, Sendable {
    // radarKind is the Control Center radar button's kind.
    static let radarKind = "com.dcadolph.Skua.control.radar"

    // nowKind is the Control Center weather button's kind, which the app
    // asks the system to redraw after each fetch.
    static let nowKind = "com.dcadolph.Skua.control.now"

    // key stores the snapshot in the App Group.
    static let key = "skua.control.now"

    // freshFor is how long a snapshot reads as current. Past it the control
    // asks the person to open Skua rather than show an old temperature.
    static let freshFor: TimeInterval = 3 * 3600

    // place is the place's name.
    let place: String
    // temp is the display temperature with its degree sign, e.g. "72°".
    let temp: String
    // condition is the sky in words, e.g. "Partly Cloudy".
    let condition: String
    // symbol is the sky's SF Symbol.
    let symbol: String
    // time is when the forecast was read.
    let time: Date

    // make builds the snapshot for a forecast at a moment, in the chosen
    // units.
    static func make(_ fc: Forecast, place: String, imperial: Bool, now: Date) -> ControlSnapshot {
        let m = Moment(fc, at: now)
        let t = imperial ? m.tempC * 1.8 + 32 : m.tempC
        return ControlSnapshot(place: place, temp: "\(Int(t.rounded()))°", condition: m.condition,
                               symbol: m.symbol, time: now)
    }

    // Label is the control's title, subtitle, and symbol.
    struct Label: Equatable, Sendable {
        // title is the main line.
        let title: String
        // subtitle is the line under it.
        let subtitle: String
        // symbol is the picture.
        let symbol: String
    }

    // label is what the control shows for a snapshot at a moment: the
    // temperature and sky while fresh, else a plain way into the app, which
    // says what to do there when Skua has no place yet.
    static func label(_ snap: ControlSnapshot?, now: Date, hasPlace: Bool = true) -> Label {
        guard hasPlace else {
            return Label(title: "Open Skua", subtitle: "to choose a place", symbol: "location.magnifyingglass")
        }
        guard let snap, now.timeIntervalSince(snap.time) < freshFor, now >= snap.time.addingTimeInterval(-300) else {
            return Label(title: "Skua", subtitle: "Tap to update", symbol: "cloud.sun.fill")
        }
        return Label(title: "\(snap.temp) \(snap.place)", subtitle: snap.condition, symbol: snap.symbol)
    }

    // saved reads the stored snapshot, nil before the first.
    static func saved() -> ControlSnapshot? {
        SharedStore.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ControlSnapshot.self, from: $0) }
    }

    // save stores a snapshot for the control and asks the system to redraw
    // it.
    static func save(_ snap: ControlSnapshot) {
        guard !TestRun.isOn else { return }
        SharedStore.defaults.set(try? JSONEncoder().encode(snap), forKey: key)
        #if os(iOS)
        if #available(iOS 18.0, *) { ControlCenter.shared.reloadControls(ofKind: nowKind) }
        #endif
    }
}
