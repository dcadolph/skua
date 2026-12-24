import AppIntents
import CoreLocation
import WidgetKit

// WidgetPlaceEntity is a place as a widget's editor lists it: the phone's own
// location first, then the places saved in the app.
struct WidgetPlaceEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Place"
    static let defaultQuery = WidgetPlaceQuery()

    // id is the place's key.
    let id: String
    // name is the place's name in the list.
    let name: String

    var displayRepresentation: DisplayRepresentation {
        id == WidgetPlaceChoice.hereID
            ? DisplayRepresentation(title: "\(name)", image: .init(systemName: "location.fill"))
            : DisplayRepresentation(title: "\(name)", image: .init(systemName: "mappin"))
    }

    // choice is the place the entity stands for.
    var choice: WidgetPlaceChoice { WidgetPlaceChoice.parse(id) }

    // here is the phone's own location.
    static let here = WidgetPlaceEntity(id: WidgetPlaceChoice.hereID, name: "Current location")

    // init wraps a saved place.
    init(_ p: SharedPlace) {
        id = p.id
        name = p.name
    }

    // init sets the key and name.
    init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

// WidgetPlaceQuery lists and finds places for the widget editor.
struct WidgetPlaceQuery: EntityQuery {
    // entities returns the places for the keys, keeping a saved place the
    // app has since removed so the widget still shows it.
    func entities(for identifiers: [String]) async throws -> [WidgetPlaceEntity] {
        identifiers.map { id in
            switch WidgetPlaceChoice.parse(id) {
            case .here: .here
            case .saved(let p): WidgetPlaceEntity(p)
            }
        }
    }

    // suggestedEntities lists the phone's own location, then the saved places.
    func suggestedEntities() async throws -> [WidgetPlaceEntity] {
        [.here] + WidgetPlaces.saved().map(WidgetPlaceEntity.init)
    }

    // defaultResult is the phone's own location.
    func defaultResult() async -> WidgetPlaceEntity? { .here }
}

// WidgetSpot is a widget's place with its forecast.
struct WidgetSpot {
    // name is the place's name.
    let name: String
    // here reports the phone's own location.
    let here: Bool
    // lat is the latitude.
    let lat: Double
    // lon is the longitude.
    let lon: Double
    // forecast is the forecast, nil when it could not be fetched.
    let forecast: Forecast?
    // hasPlace is false when Skua has nowhere to look yet.
    var hasPlace = true

    // nowhere is the spot before there is any place.
    static let nowhere = WidgetSpot(name: "", here: true, lat: 0, lon: 0, forecast: nil, hasPlace: false)

    // zone is the place's time zone: the phone's own for its location, and
    // the one the forecast implies for a saved place.
    var zone: TimeZone {
        if here { return .current }
        return forecast.flatMap(PlaceClock.inferred) ?? .current
    }

    // link opens the app on the spot's place.
    var link: URL {
        here ? AppLink.here.url : AppLink.place(SharedPlace(name: name, lat: lat, lon: lon)).url
    }

    // load resolves a choice and fetches its forecast, with the air quality
    // read when extras is set, for a design that shows it. With no place it
    // fetches nothing.
    static func load(_ choice: WidgetPlaceChoice, extras: Bool = false) async -> WidgetSpot {
        let last = SharedStore.lastLocation()
        guard let p = WidgetPlaces.resolve(choice, live: liveLocation(), fix: WidgetPlaces.fix(),
                                           last: last.map { ($0.lat, $0.lon, $0.name) }) else { return .nowhere }
        async let got = try? WeatherKitProvider.forecastWithFallback(lat: p.lat, lon: p.lon)
        let air = extras ? try? await SkuaClient.shared.airQuality(lat: p.lat, lon: p.lon) : nil
        let fc = await got.map { AirReads.attach($0, air: air) }
        return WidgetSpot(name: p.name, here: p.here, lat: p.lat, lon: p.lon, forecast: fc)
    }

    // liveLocation is where the system last placed the phone, when the person
    // lets widgets use location and the fix is under an hour old.
    private static func liveLocation() -> (lat: Double, lon: Double)? {
        let m = CLLocationManager()
        #if os(iOS)
        guard m.isAuthorizedForWidgetUpdates else { return nil }
        #endif
        guard let loc = m.location, -loc.timestamp.timeIntervalSinceNow < 3600 else { return nil }
        return (loc.coordinate.latitude, loc.coordinate.longitude)
    }
}
