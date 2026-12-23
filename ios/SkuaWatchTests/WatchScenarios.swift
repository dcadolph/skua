import Foundation

@testable import SkuaWatch

// Scenario is one weather moment the complication tests draw: a cached
// forecast, the time the complication shows it, and the units.
struct Scenario {
    // name names the scenario in failures and folder names.
    let name: String
    // stored is the cached forecast, nil before the first fetch.
    let stored: WatchCache.Stored?
    // date is the moment drawn.
    let date: Date
    // imperial picks the units.
    let imperial: Bool

    // fc is the scenario's forecast.
    var fc: Forecast? { stored?.forecast }

    // entry is the complication entry for the scenario.
    var entry: SkuaEntry { SkuaEntry(date: date, stored: stored) }
}

// Scenarios builds the weather the tests sweep: ordinary days in both units,
// rain now and soon, snow, extreme heat and cold, a stale forecast, a forecast
// missing its series, night, a half-hour time zone, and no forecast at all.
enum Scenarios {
    // now is the tests' fixed moment, 2027-01-15 08:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    // Weather sets one scenario's numbers.
    struct Weather {
        // tempC is the temperature now.
        var tempC = 10.0
        // feelsC is the feels-like temperature now.
        var feelsC = 8.0
        // condition is the sky now.
        var condition = "Partly Cloudy"
        // precipMM is the precipitation now.
        var precipMM = 0.0
        // windKph is the wind now.
        var windKph = 20.0
        // gustKph is the gust now.
        var gustKph = 35.0
        // humidity is the humidity now.
        var humidity = 65
        // uv is the UV index now.
        var uv = 3.0
        // dewC is the dew point now.
        var dewC = 4.0
        // highC is today's high.
        var highC = 14.0
        // lowC is today's low.
        var lowC = 4.0
        // prob is each hour's chance of rain.
        var prob = 10
        // isDay reports daylight now.
        var isDay = true
        // sunrise is today's sunrise, in hours from now.
        var sunrise = -1.0
        // sunset is today's sunset, in hours from now.
        var sunset = 9.0
        // minutes is the next hour's nowcast, nil for none.
        var minutes: [MinutePoint]? = nil
        // air is the air quality, nil for none.
        var air: AirQuality? = nil
        // moon is the moon, nil for none.
        var moon: MoonInfo? = MoonInfo(phase: 0.5, illumination: 1, name: "Full Moon", index: 4)
        // hours is how many hourly points there are.
        var hours = 24
        // days is how many daily points there are.
        var days = 2
    }

    // minutes builds a nowcast: wet over the given minutes, dry elsewhere.
    static func minutes(from start: Date, wet: Range<Int>, kind: String = "rain", rate: Double = 3) -> [MinutePoint] {
        (0..<60).map { i in
            let w = wet.contains(i)
            return MinutePoint(time: start.addingTimeInterval(Double(i) * 60), mmPerHour: w ? rate : 0,
                               chance: w ? 0.9 : 0.05, kind: w ? kind : "none")
        }
    }

    // forecast assembles a forecast observed at a moment.
    static func forecast(_ w: Weather, observed at: Date) -> Forecast {
        let current = Current(
            time: at, condition: w.condition, tempC: w.tempC, apparentTempC: w.feelsC, precipMM: w.precipMM,
            windKph: w.windKph, humidity: w.humidity, windDirDeg: 315, uvIndex: w.uv, pressureHPa: 1015,
            dewPointC: w.dewC, visibilityKm: 16, windGustKph: w.gustKph, cloudCover: 40, isDay: w.isDay)
        let hourly = (0..<w.hours).map { i in
            HourlyPoint(
                time: at.addingTimeInterval(Double(i) * 3600), condition: w.condition,
                tempC: w.tempC + sin(Double(i) / 4) * 3, apparentTempC: w.feelsC + sin(Double(i) / 4) * 3,
                precipMM: w.precipMM, windKph: w.windKph, windGustKph: w.gustKph, windDirDeg: 315,
                humidity: w.humidity, pressureHPa: 1015 - Double(i) * 0.4, dewPointC: w.dewC, cloudCover: 40,
                uvIndex: w.uv, precipProb: w.prob)
        }
        let daily = (0..<w.days).map { d in
            let base = at.addingTimeInterval(Double(d) * 86_400)
            return DailyPoint(
                date: base, sunrise: base.addingTimeInterval(w.sunrise * 3600),
                sunset: base.addingTimeInterval(w.sunset * 3600), condition: w.condition, highC: w.highC,
                lowC: w.lowC, apparentHighC: nil, apparentLowC: nil, uvIndexMax: max(w.uv, 5), precipSumMM: nil,
                windMaxKph: nil, windGustMaxKph: nil, daylightSec: nil, precipProb: w.prob)
        }
        var fc = Forecast(
            source: "test", location: Location(lat: 55.86, lon: -4.25), moon: w.moon, yesterday: nil,
            current: current, minutely: nil, hourly: hourly, daily: daily, minutes: w.minutes)
        fc.air = w.air
        return fc
    }

    // stored wraps a forecast as the watch caches it.
    static func stored(_ fc: Forecast, place: String = "Glasgow", zone: String = "UTC", fetched: Date = now) -> WatchCache.Stored {
        WatchCache.Stored(forecast: fc, fetchedAt: fetched, place: place, zone: zone, lat: 55.86, lon: -4.25)
    }

    // scenario builds a named scenario observed now.
    static func make(_ name: String, _ w: Weather, imperial: Bool = true, place: String = "Glasgow",
                     zone: String = "UTC") -> Scenario {
        Scenario(name: name, stored: stored(forecast(w, observed: now), place: place, zone: zone), date: now,
                 imperial: imperial)
    }

    // all are every scenario.
    static var all: [Scenario] {
        var rainNow = Weather()
        rainNow.condition = "Rain"
        rainNow.precipMM = 2.5
        rainNow.prob = 90
        rainNow.humidity = 97
        rainNow.minutes = minutes(from: now, wet: 0..<25)

        var rainSoon = Weather()
        rainSoon.condition = "Cloudy"
        rainSoon.prob = 70
        rainSoon.minutes = minutes(from: now, wet: 20..<60)

        var snow = Weather()
        snow.tempC = -12
        snow.feelsC = -19
        snow.condition = "Snow"
        snow.precipMM = 1
        snow.highC = -8
        snow.lowC = -15
        snow.dewC = -14
        snow.prob = 80
        snow.minutes = minutes(from: now, wet: 0..<60, kind: "snow", rate: 1)

        var heat = Weather()
        heat.tempC = 47
        heat.feelsC = 52
        heat.condition = "Clear"
        heat.highC = 49
        heat.lowC = 33
        heat.uv = 12
        heat.humidity = 8
        heat.dewC = 2
        heat.prob = 0
        heat.air = AirQuality(time: now, category: "Unhealthy", usAqi: 185, pm25: 95, pm10: 140, ozone: 120,
                              no2: 40, uvIndex: 12)

        var cold = Weather()
        cold.tempC = -40
        cold.feelsC = -58
        cold.condition = "Blowing Snow"
        cold.windKph = 95
        cold.gustKph = 140
        cold.highC = -36
        cold.lowC = -44
        cold.dewC = -43
        cold.uv = 0

        var leastRisky = Weather()
        leastRisky.condition = "Thunderstorms"
        leastRisky.prob = 35

        var stayIn = Weather()
        stayIn.condition = "Thunderstorms"
        stayIn.prob = 70

        var night = Weather()
        night.isDay = false
        night.condition = "Clear"
        night.uv = 0
        night.sunrise = -14
        night.sunset = -3

        var sparse = Weather()
        sparse.hours = 0
        sparse.days = 0
        sparse.moon = nil

        let stale = Scenario(
            name: "stale", stored: stored(forecast(Weather(), observed: now.addingTimeInterval(-3 * 3600)),
                                          fetched: now.addingTimeInterval(-3 * 3600)),
            date: now, imperial: true)

        return [
            make("mild-f", Weather()),
            make("mild-c", Weather(), imperial: false),
            make("rain-now", rainNow),
            make("rain-soon", rainSoon),
            make("snow-c", snow, imperial: false),
            make("heat-f", heat, place: "Llanfairpwllgwyngyll"),
            make("cold-f", cold),
            make("least-risky", leastRisky),
            make("stay-in", stayIn),
            make("night", night),
            make("kolkata", Weather(), imperial: false, place: "Kolkata", zone: "Asia/Kolkata"),
            make("sparse", sparse),
            stale,
            Scenario(name: "no-forecast", stored: nil, date: now, imperial: true),
        ]
    }
}
