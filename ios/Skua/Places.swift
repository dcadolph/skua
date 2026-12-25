import CoreLocation
import SwiftUI

// SavedPlace is one saved location.
struct SavedPlace: Codable, Identifiable, Equatable {
    let name: String
    let lat: Double
    let lon: Double
    // region is the state and country, which tells apart two places that
    // share a name. Places saved before it existed have none.
    var region: String? = nil
    var id: String { "\(name)|\(lat)|\(lon)" }
}

// GeoResult is one hit from the Open-Meteo geocoder.
struct GeoResult: Codable, Identifiable {
    let id: Int
    let name: String
    let latitude: Double
    let longitude: Double
    let admin1: String?
    let country: String?

    // region is the state and country, nil when the geocoder has neither.
    var region: String? {
        let parts = [admin1, country].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // label renders the place with its region for the results list.
    var label: String {
        [name, admin1, country].compactMap { $0 }.joined(separator: ", ")
    }
}

// geoSearch queries the free Open-Meteo geocoder. It returns nil when no answer
// came, which is not the same as a name nobody knows.
func geoSearch(_ query: String) async -> [GeoResult]? {
    var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
    comps.queryItems = [
        URLQueryItem(name: "name", value: query),
        URLQueryItem(name: "count", value: "8"),
    ]
    struct Response: Codable { let results: [GeoResult]? }
    // A person is watching an empty list, so a stalled lookup is given up early.
    guard let (data, reply) = try? await URLSession.shared.data(for: URLRequest(url: comps.url!, timeoutInterval: 10)),
        (reply as? HTTPURLResponse)?.statusCode == 200,
        let resp = try? JSONDecoder().decode(Response.self, from: data)
    else { return nil }
    return resp.results ?? []
}

// freshPlaces waits for typing to pause, then looks the name up. It returns nil
// when a newer query canceled this one, so a late reply never replaces the
// newer results. A lookup that gets no answer is asked twice more, since typing
// has stopped and nothing else would ask again.
func freshPlaces(
    _ query: String,
    pause: Duration = .milliseconds(250),
    again: Duration = .seconds(1),
    search: (String) async -> [GeoResult]? = geoSearch
) async -> [GeoResult]? {
    let trimmed = query.trimmingCharacters(in: .whitespaces)
    guard trimmed.count >= 2 else { return [] }
    try? await Task.sleep(for: pause)
    guard !Task.isCancelled else { return nil }
    for wait in [again, again, nil] {
        let found = await search(trimmed)
        guard !Task.isCancelled else { return nil }
        if let found { return found }
        guard let wait else { break }
        try? await Task.sleep(for: wait)
        guard !Task.isCancelled else { return nil }
    }
    return []
}

// PlacesStore persists the saved location list.
@MainActor
final class PlacesStore: ObservableObject {
    // places is the saved list.
    @Published var places: [SavedPlace] {
        didSet { save() }
    }

    private static let storageKey = "skua.places"
    // stored reports whether the list is read from and written to the saved
    // list. A debug capture keeps it off so no saved place reaches a picture.
    private let stored: Bool

    init(stored: Bool = true) {
        self.stored = stored
        places = stored ? Self.saved() : []
        if stored { WidgetPlaces.share(places.map { SharedPlace(name: $0.name, lat: $0.lat, lon: $0.lon) }) }
    }

    // reload re-reads the list after it changes on another device.
    func reload() {
        guard stored else { return }
        let saved = Self.saved()
        if saved != places { places = saved }
    }

    // savedList is the stored list, for readers outside the store such as
    // the watch link.
    nonisolated static func savedList() -> [SavedPlace] { saved() }

    // saved decodes the stored list, empty when there is none.
    nonisolated private static func saved() -> [SavedPlace] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
            let saved = try? JSONDecoder().decode([SavedPlace].self, from: data)
        else { return [] }
        return saved
    }

    // add saves a place once.
    func add(_ p: SavedPlace) {
        if !places.contains(p) {
            places.append(p)
        }
    }

    // remove drops a place.
    func remove(_ p: SavedPlace) {
        places.removeAll { $0 == p }
    }

    private func save() {
        guard stored else { return }
        if let data = try? JSONEncoder().encode(places) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
        WidgetPlaces.share(places.map { SharedPlace(name: $0.name, lat: $0.lat, lon: $0.lon) })
        #if os(iOS)
        WatchLink.shared.sendContext(shown: nil)
        #endif
    }
}

// LocationSheet searches for places and switches the dashboard between them.
struct LocationSheet: View {
    @ObservedObject var places: PlacesStore
    // onPick receives the chosen coordinate and name.
    let onPick: (CLLocationCoordinate2D, String) -> Void
    // onMyLocation re-requests the device position.
    let onMyLocation: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [GeoResult] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        onMyLocation()
                        dismiss()
                    } label: {
                        Label("My location", systemImage: "location.fill")
                            .foregroundStyle(Theme.accent)
                    }
                }
                if !results.isEmpty {
                    Section("Results") {
                        ForEach(results) { r in
                            Button {
                                let place = SavedPlace(name: r.name, lat: r.latitude, lon: r.longitude, region: r.region)
                                places.add(place)
                                onPick(CLLocationCoordinate2D(latitude: r.latitude, longitude: r.longitude), r.name)
                                dismiss()
                            } label: {
                                Text(r.label)
                            }
                        }
                    }
                }
                if !places.places.isEmpty {
                    Section("Saved") {
                        ForEach(places.places) { p in
                            Button {
                                onPick(CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), p.name)
                                dismiss()
                            } label: {
                                Text([p.name, p.region].compactMap { $0 }.joined(separator: ", "))
                            }
                        }
                        .onDelete { idx in
                            for i in idx {
                                places.remove(places.places[i])
                            }
                        }
                    }
                }
            }
            .pageList()
            .searchable(text: $query, prompt: "Search a place")
            .task(id: query) {
                guard let found = await freshPlaces(query) else { return }
                results = found
            }
            .navigationTitle("Locations")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(Theme.pageScheme)
    }
}
