import Foundation

// PlaceClock holds the time zone of the place on screen, so weather times read
// in the place's local time. The GPS fix uses the device's zone.
enum PlaceClock {
    nonisolated(unsafe) static var zone: TimeZone = .current

    // inferred reads a place's zone from its forecast: each day starts at the
    // place's midnight, which fixes the offset up to a whole day, and the
    // longitude picks between the two offsets that fit. The result is a
    // fixed offset, right for the days a forecast covers outside a daylight
    // saving change. It is nil when the forecast has no days.
    static func inferred(_ fc: Forecast) -> TimeZone? {
        guard let first = fc.daily.first?.date else { return nil }
        let secs = ((Int(first.timeIntervalSince1970.rounded()) % 86_400) + 86_400) % 86_400
        let guess = fc.location.lon * 240
        let west = -secs
        let east = 86_400 - secs
        let pick = abs(Double(west) - guess) <= abs(Double(east) - guess) ? west : east
        return TimeZone(secondsFromGMT: pick)
    }

    // calendar is the reader's calendar on the shown place's clock.
    static var calendar: Calendar {
        var cal = Calendar.current
        cal.timeZone = zone
        return cal
    }

    // deviceDay is the device's midnight on the calendar day that a forecast day
    // names at the shown place, so the two line up across time zones.
    static func deviceDay(_ date: Date) -> Date {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return Calendar.current.date(from: day) ?? date
    }
}

extension Date {
    // placeHour formats the hour in the shown place's zone, like "9 AM".
    var placeHour: String { formatted(Date.FormatStyle(timeZone: PlaceClock.zone).hour()) }
    // placeTime formats the time in the shown place's zone, like "9:41 AM".
    var placeTime: String {
        formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: PlaceClock.zone))
    }
    // startClock formats when something begins, like "9 AM" on the hour and
    // "2:30 PM" off it, in the phone's own zone unless told another.
    func startClock(in zone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let style = Date.FormatStyle(timeZone: zone).hour()
        return formatted(cal.component(.minute, from: self) == 0 ? style : style.minute())
    }
    // placeStyle is a format style in the shown place's zone, to build on.
    static var placeStyle: Date.FormatStyle { Date.FormatStyle(timeZone: PlaceClock.zone) }
}

// These types mirror the JSON the Skua backend returns.

// Location is a geographic coordinate.
struct Location: Codable, Equatable {
    let lat: Double
    let lon: Double
}

// Current holds present weather conditions.
struct Current: Codable {
    let time: Date
    let condition: String
    let tempC: Double
    let apparentTempC: Double
    let precipMM: Double
    let windKph: Double
    let humidity: Int
    let windDirDeg: Int
    let uvIndex: Double
    let pressureHPa: Double
    let dewPointC: Double
    let visibilityKm: Double
    let windGustKph: Double
    let cloudCover: Int
    let isDay: Bool
}

// MinutelyPoint is expected precipitation for one short interval.
struct MinutelyPoint: Codable {
    let time: Date
    let precipMM: Double
}

// MinutePoint is one minute of the precipitation nowcast at full resolution.
struct MinutePoint: Codable {
    // time is the start of the minute.
    let time: Date
    // mmPerHour is the precipitation intensity in millimeters per hour.
    let mmPerHour: Double
    // chance is the probability that precipitation falls in the minute, as a
    // 0 to 1 fraction.
    let chance: Double
    // kind is the precipitation type, e.g. "rain" or "snow", "none" when dry.
    let kind: String
}

// HourlyPoint is the forecast for a single hour, carrying every graphable
// series. The enriched fields are optional so an older backend still decodes.
struct HourlyPoint: Codable, Identifiable {
    let time: Date
    let condition: String
    let tempC: Double
    let apparentTempC: Double?
    let precipMM: Double
    let windKph: Double
    let windGustKph: Double?
    let windDirDeg: Int?
    let humidity: Int?
    let pressureHPa: Double?
    let dewPointC: Double?
    let cloudCover: Int?
    let uvIndex: Double?
    let precipProb: Int
    var id: Date { time }
}

// FieldNote is one entry in Bonxie's field notes, like a migration night, with
// the window of hours it covers.
struct FieldNote: Codable, Hashable {
    let kind: String
    let title: String
    let text: String
    // group is the wildlife group the note is about, nil for weather alone.
    let group: String?
    let start: Date
    let end: Date
}

// Wildlife is what people reported near the place lately, from iNaturalist.
struct Wildlife: Codable {
    // groups hold the species by group, birds first, empty groups left out.
    let groups: [WildlifeGroup]
    let today: Featured?
    let radiusKm: Int
}

// WildlifeGroup is one group's reports, like birds over the past week.
struct WildlifeGroup: Codable, Hashable, Identifiable {
    let key: String
    let label: String
    let days: Int
    let species: [WildlifeSpecies]
    var id: String { key }
}

// WildlifeSpecies is one species reported nearby, with a licensed photo when
// one exists. name is the common name, or the scientific name when there is none.
struct WildlifeSpecies: Codable, Hashable, Identifiable {
    let taxonId: Int
    let name: String
    let common: String
    let scientific: String
    let group: String
    let count: Int
    let photoUrl: String
    let photoCredit: String
    let photoLicense: String
    let url: String
    var id: Int { taxonId }

    // articleURL is the species' Wikipedia article, found by its scientific
    // name, which Wikipedia sends on to the article under the common name.
    // It is nil for a species with no scientific name.
    var articleURL: URL? {
        let name = scientific.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty,
            let path = name.replacingOccurrences(of: " ", with: "_")
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
        else { return nil }
        return URL(string: "https://en.wikipedia.org/wiki/" + path)
    }
}

// Featured is the creature of the day and a short fact about it.
struct Featured: Codable {
    let species: WildlifeSpecies
    // fact is the opening of its Wikipedia article, empty when there is none.
    let fact: String
    // factUrl is the Wikipedia article the fact comes from, empty when unknown.
    let factUrl: String
}

// DailyPoint is the forecast for a single day.
struct DailyPoint: Codable, Identifiable {
    let date: Date
    let sunrise: Date
    let sunset: Date
    let condition: String
    let highC: Double
    let lowC: Double
    let apparentHighC: Double?
    let apparentLowC: Double?
    let uvIndexMax: Double
    let precipSumMM: Double?
    let windMaxKph: Double?
    let windGustMaxKph: Double?
    let daylightSec: Double?
    let precipProb: Int
    var id: Date { date }
}

// MoonInfo is the computed lunar phase.
struct MoonInfo: Codable {
    let phase: Double
    let illumination: Double
    let name: String
    let index: Int
}

// Forecast is the normalized weather result.
// NullableArray decodes a JSON array and treats an explicit null as empty. The
// on-device core is Go, which marshals a nil slice as null rather than [], so a
// valid but empty list would otherwise fail to decode. A malformed array still
// throws, keeping a real decode failure visible instead of silently emptying it.
@propertyWrapper
struct NullableArray<Element: Codable>: Codable {
    // wrappedValue is the decoded list, empty when the source was null.
    var wrappedValue: [Element]

    // init wraps an existing list.
    init(wrappedValue: [Element]) { self.wrappedValue = wrappedValue }

    // init decodes the list, mapping a null value to an empty list.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            wrappedValue = []
            return
        }
        wrappedValue = try container.decode([Element].self)
    }

    // encode writes the list back out.
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

// KeyedDecodingContainer decodes a missing NullableArray key as an empty list,
// so a field the core omits when empty reads the same as one sent as null.
extension KeyedDecodingContainer {
    // decode treats an absent key for a NullableArray as an empty list.
    func decode<Element: Codable>(_ type: NullableArray<Element>.Type, forKey key: Key) throws -> NullableArray<Element> {
        try decodeIfPresent(type, forKey: key) ?? NullableArray(wrappedValue: [])
    }
}

// Forecast is the normalized forecast the app renders.
struct Forecast: Codable {
    let source: String
    let location: Location
    let moon: MoonInfo?
    let yesterday: DailyPoint?
    let current: Current
    let minutely: [MinutelyPoint]?
    @NullableArray var hourly: [HourlyPoint]
    @NullableArray var daily: [DailyPoint]
    // minutes is the next hour's nowcast minute by minute, nil when the source
    // has none, as the fallback does.
    var minutes: [MinutePoint]? = nil
    // air is the air quality the phone sends the watch with the forecast,
    // nil from a source that has none.
    var air: AirQuality? = nil
}

// Voice is the skua's line and briefing.
struct Voice: Codable {
    let line: String
    let briefing: String
    // art names Bonxie's picture for the weather, like "rain", nil when none fits.
    let art: String?
}

// AirQuality holds current air-quality conditions.
struct AirQuality: Codable {
    let time: Date
    let category: String
    let usAqi: Int
    let pm25: Double
    let pm10: Double
    let ozone: Double
    let no2: Double
    let uvIndex: Double
}

// Aurora is the current auroral activity: the planetary Kp index, a plain-word
// level, and whether the northern lights are likely visible from here.
struct Aurora: Codable {
    let time: Date
    let kp: Double
    let level: String
    let visible: Bool
}

// ForecastChange is one way today's forecast moved since yesterday's. Was and now
// are Celsius for a high, percent for a rain chance, and Unix seconds for a rain
// arrival.
struct ForecastChange: Codable, Hashable {
    let kind: String
    let was: Double
    let now: Double
}

// Fact is a "this day in history" note from Wikipedia, in the year it happened.
struct Fact: Codable {
    let year: Int
    let text: String
    let title: String
}

// Marine is the coastal sea state: wave and swell height, period, and direction.
// Available is false inland, where the card hides itself.
struct Marine: Codable {
    let available: Bool
    let time: Date
    let waveHeightM: Double
    let waveDirectionDeg: Int
    let wavePeriodS: Double
    let swellHeightM: Double
    let swellPeriodS: Double
}

// RadarFrame is one radar tile layer.
struct RadarFrame: Codable, Identifiable {
    let time: Date
    let path: String
    let future: Bool
    var id: String { path }
}

// Radar is the set of renderable radar frames, past then forecast, plus the
// infrared satellite frames for the alternate view.
struct Radar: Codable {
    let host: String
    @NullableArray var frames: [RadarFrame]
    @NullableArray var satellite: [RadarFrame]
}

// Alert is one active weather alert.
struct WeatherAlert: Codable, Identifiable {
    let event: String
    let headline: String
    let severity: String
    let urgency: String
    let area: String
    let onset: Date
    let ends: Date
    let description: String
    let instruction: String
    var id: String { event + area + headline }

    // end is when the hazard ends, nil when none is stated, which the core
    // sends as the year 1.
    var end: Date? { ends.timeIntervalSince1970 > 0 ? ends : nil }

    // stands reports whether the warning still holds at a moment. One with no
    // stated end stands until a check says otherwise.
    func stands(at now: Date) -> Bool { end.map { $0 > now } ?? true }
}

// Alerts is the set of active alerts, most severe first.
struct Alerts: Codable {
    let alerts: [WeatherAlert]
}

// TideEvent is a single high or low water extreme.
struct TideEvent: Codable, Identifiable {
    let time: Date
    let type: String
    let heightFt: Double
    var id: Date { time }
    // isHigh reports whether this extreme is a high tide.
    var isHigh: Bool { type == "high" }
}

// Lightning is the near-term thunderstorm and strike risk. level 0 (none) hides
// the panel; 1 to 4 climb from a low watch to extreme.
struct Lightning: Codable {
    let risk: String
    let level: Int
    let imminent: Bool
    let next: Date
    let hasNext: Bool
    let peakCapeJPerKg: Double
    let stormHours: Int
    let headline: String
}

// Tides holds high and low water for the coast nearest a location. available is
// false inland, which is how the dashboard knows to hide the panel.
struct Tides: Codable {
    let available: Bool
    let stationId: String
    let stationName: String
    let state: String
    let distanceKm: Double
    let datum: String
    let units: String
    let events: [TideEvent]
}

// isNight reports whether a time falls outside daylight, using the matching
// day's sunrise and sunset in the place's own zone, and an hour-of-day guess
// when the forecast has no such day.
func isNight(_ time: Date, daily: [DailyPoint]) -> Bool {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = PlaceClock.zone
    if let day = daily.first(where: { cal.isDate($0.date, inSameDayAs: time) }) {
        return time < day.sunrise || time >= day.sunset
    }
    let hour = cal.component(.hour, from: time)
    return hour < 6 || hour >= 20
}

// TestRun marks a debug capture run. A capture shares the real app's storage,
// so while it is on, nothing writes the owner's records, Bonxie's notes, the
// widget's place, or notifications.
enum TestRun {
    nonisolated(unsafe) static var isOn = false
}
