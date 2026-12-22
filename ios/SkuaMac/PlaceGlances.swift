import CoreLocation
import SwiftUI

// PlaceGlance is the short read on a place the sidebar shows: what it is like
// there now and the day's high and low.
struct PlaceGlance: Equatable {
    let tempC: Double
    let condition: String
    let isDay: Bool
    let highC: Double?
    let lowC: Double?

    // init reads a glance from a full forecast.
    init(_ fc: Forecast) {
        tempC = fc.current.tempC
        condition = fc.current.condition
        isDay = fc.current.isDay
        highC = fc.daily.first?.highC
        lowC = fc.daily.first?.lowC
    }
}

// PlaceGlances keeps a glance at every place in the sidebar, fetched in the
// background so each row shows its own weather without being opened.
@MainActor
final class PlaceGlances: ObservableObject {
    // hereKey keys the Mac's own position.
    static let hereKey = "here"
    // staleAfter is how old a glance may get before it is fetched again.
    private static let staleAfter: TimeInterval = 20 * 60

    // glances maps a place's id, or hereKey, to its glance.
    @Published private(set) var glances: [String: PlaceGlance] = [:]
    private var fetchedAt: [String: Date] = [:]

    // refresh fetches every place whose glance is missing or stale, all at once.
    func refresh(_ places: [SavedPlace], here: CLLocationCoordinate2D?) async {
        var due: [(String, Double, Double)] = places.map { ($0.id, $0.lat, $0.lon) }
        if let here { due.append((Self.hereKey, here.latitude, here.longitude)) }
        let now = Date()
        due = due.filter { item in
            guard let at = fetchedAt[item.0] else { return true }
            return now.timeIntervalSince(at) > Self.staleAfter
        }
        guard !due.isEmpty else { return }
        await withTaskGroup(of: (String, PlaceGlance?).self) { group in
            for (id, lat, lon) in due {
                group.addTask {
                    let fc = try? await WeatherKitProvider.forecastWithFallback(lat: lat, lon: lon)
                    return (id, fc.map(PlaceGlance.init))
                }
            }
            for await (id, glance) in group {
                guard let glance else { continue }
                glances[id] = glance
                fetchedAt[id] = Date()
            }
        }
    }

    // take records the forecast on screen as its place's glance, so the row
    // for the shown place always matches the dashboard.
    func take(_ fc: Forecast, for id: String) {
        glances[id] = PlaceGlance(fc)
        fetchedAt[id] = Date()
    }
}
