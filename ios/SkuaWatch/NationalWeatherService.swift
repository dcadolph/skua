import Foundation

// NationalWeatherService asks the National Weather Service for the official
// warnings at a point, the way the Go core does for the phone. The request
// carries the point and nothing else about the person.
enum NationalWeatherService {
    // limit is the longest an ask may take, in seconds.
    static let limit: TimeInterval = 10

    // Trouble is an answer that says nothing about the warnings.
    struct Trouble: Error {
        // status is the HTTP status that came back.
        let status: Int
    }

    // Answer is the service's GeoJSON, down to the fields the watch shows.
    private struct Answer: Decodable {
        // Feature is one warning in the answer.
        struct Feature: Decodable {
            let properties: Properties
        }

        // Properties are a warning's fields, any of which may be null.
        struct Properties: Decodable {
            let event: String?
            let headline: String?
            let severity: String?
            let areaDesc: String?
            let onset: String?
            let ends: String?
            let expires: String?
            let instruction: String?
            let urgency: String?
            let messageType: String?
            let status: String?
        }

        let features: [Feature]
    }

    // session keeps no cookies or cache, and gives up at the limit.
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = limit
        c.timeoutIntervalForResource = limit
        return URLSession(configuration: c)
    }()

    // warnings returns the active warnings at a point, most severe first.
    static func warnings(lat: Double, lon: Double) async throws -> [WeatherAlert] {
        let (data, response) = try await session.data(for: request(lat: lat, lon: lon))
        return try read(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    // request is the ask for a point. It names a fixed language, since the
    // system would otherwise send the person's own.
    static func request(lat: Double, lon: Double) -> URLRequest {
        let point = String(format: "%.4f,%.4f", lat, lon)
        var r = URLRequest(url: URL(string: "https://api.weather.gov/alerts/active?point=\(point)")!)
        r.setValue("skua (skuaweather.com, hello@skuaweather.com)", forHTTPHeaderField: "User-Agent")
        r.setValue("application/geo+json", forHTTPHeaderField: "Accept")
        r.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        return r
    }

    // read turns an answer into warnings, most severe first and otherwise in
    // the service's order, without the notices that no longer stand. A 400 is a place the service does not cover, which
    // has none. Any other status but 200, or a body that does not decode, throws.
    static func read(_ data: Data, status: Int) throws -> [WeatherAlert] {
        if status == 400 { return [] }
        guard status == 200 else { throw Trouble(status: status) }
        let all = try JSONDecoder().decode(Answer.self, from: data).features.map(\.properties)
            .filter { !notStanding($0) }.map(warning)
        return all.enumerated()
            .sorted { (rank($0.element.severity), $0.offset) < (rank($1.element.severity), $1.offset) }
            .map(\.element)
    }

    // notStanding reports whether a notice is over, takes a warning back, or is
    // not a real one, by the core's own rule. A missing or unknown value never
    // drops a warning.
    private static func notStanding(_ p: Answer.Properties) -> Bool {
        p.urgency?.lowercased() == "past" || p.messageType?.lowercased() == "cancel"
            || ["test", "exercise", "system", "draft"].contains(p.status?.lowercased() ?? "")
    }

    // warning builds the app's warning from the service's fields. The end
    // falls back to the expiry, and a missing time is the core's year 1.
    private static func warning(_ p: Answer.Properties) -> WeatherAlert {
        WeatherAlert(
            event: p.event ?? "", headline: p.headline ?? "", severity: p.severity ?? "", urgency: "",
            area: p.areaDesc ?? "", onset: time(p.onset) ?? .distantPast,
            ends: time(p.ends) ?? time(p.expires) ?? .distantPast, description: "", instruction: p.instruction ?? "")
    }

    // rank orders the severity bands, most severe first.
    private static func rank(_ severity: String) -> Int {
        ["Extreme", "Severe", "Moderate", "Minor"].firstIndex(of: severity) ?? 4
    }

    // time reads a timestamp, nil when it is missing or malformed.
    private static func time(_ s: String?) -> Date? {
        s.flatMap { try? Date($0, strategy: .iso8601) }
    }
}
