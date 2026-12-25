import Foundation

// WeatherFeeds are the requests a load makes, one per service, so a test can
// answer each when it likes.
struct WeatherFeeds: Sendable {
    // At fetches something for a point.
    typealias At<T> = @Sendable (_ lat: Double, _ lon: Double) async throws -> T

    // forecast fetches the forecast.
    var forecast: At<Forecast>
    // air fetches the air quality.
    var air: At<AirQuality>
    // warnings fetches the official warnings, as the core's JSON.
    var warnings: At<String>
    // radar fetches the radar frame index.
    var radar: @Sendable () async throws -> Radar
    // tides fetches the nearest coast's high and low water.
    var tides: At<Tides>
    // lightning fetches the storm and strike risk.
    var lightning: At<Lightning>
    // aurora fetches the auroral activity.
    var aurora: At<Aurora>
    // marine fetches the sea state.
    var marine: At<Marine>
    // fact fetches the note for a month and day.
    var fact: @Sendable (_ month: Int, _ day: Int) async throws -> Fact
    // history fetches the last month of weather, as the core's JSON.
    var history: At<String>
    // wildlife fetches what was reported nearby, as the core's JSON.
    var wildlife: At<String>

    // live asks the real services.
    static let live = WeatherFeeds(
        forecast: { try await WeatherKitProvider.forecastWithFallback(lat: $0, lon: $1) },
        air: { try await SkuaClient.shared.airQuality(lat: $0, lon: $1) },
        warnings: { try await SkuaClient.shared.alertsJSON(lat: $0, lon: $1) },
        radar: { try await SkuaClient.shared.radar() },
        tides: { try await SkuaClient.shared.tides(lat: $0, lon: $1) },
        lightning: { try await SkuaClient.shared.lightning(lat: $0, lon: $1) },
        aurora: { try await SkuaClient.shared.aurora(lat: $0, lon: $1) },
        marine: { try await SkuaClient.shared.marine(lat: $0, lon: $1) },
        fact: { try await SkuaClient.shared.fact(month: $0, day: $1) },
        history: { try await SkuaClient.shared.history(lat: $0, lon: $1) },
        wildlife: { try await SkuaClient.shared.wildlifeJSON(lat: $0, lon: $1) })
}
