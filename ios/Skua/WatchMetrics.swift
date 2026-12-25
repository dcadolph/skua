import Foundation
import SwiftUI

// WeatherMetric names one value a watch complication can show. Every metric
// reads only what the forecast carries, and a reading is nil when the
// forecast has nothing for it, so nothing on the face is made up.
enum WeatherMetric: String, CaseIterable, Codable, Sendable {
    case temperature, feelsLike, highLow, condition, rainNextHour, rainChance, uv, wind, gusts
    case humidity, dewPoint, pressure, visibility, cloudCover, sun, moon, bestHour, bonxie
    case airQuality

    // title is the metric's name in full, e.g. "Feels like".
    var title: String {
        switch self {
        case .temperature: "Temperature"
        case .feelsLike: "Feels like"
        case .highLow: "High and low"
        case .condition: "Conditions"
        case .rainNextHour: "Rain next hour"
        case .rainChance: "Chance of rain"
        case .uv: "UV index"
        case .wind: "Wind"
        case .gusts: "Wind gusts"
        case .humidity: "Humidity"
        case .dewPoint: "Dew point"
        case .pressure: "Pressure"
        case .visibility: "Visibility"
        case .cloudCover: "Cloud cover"
        case .sun: "Sunrise and sunset"
        case .moon: "Moon phase"
        case .bestHour: "Best hour outside"
        case .bonxie: "Bonxie"
        case .airQuality: "Air quality"
        }
    }

    // label is the metric's short tag for a tight slot, e.g. "Feels".
    var label: String {
        switch self {
        case .temperature: "Temp"
        case .feelsLike: "Feels"
        case .highLow: "Today"
        case .condition: "Sky"
        case .rainNextHour: "Rain"
        case .rainChance: "Chance"
        case .uv: "UV"
        case .wind: "Wind"
        case .gusts: "Gusts"
        case .humidity: "Humid"
        case .dewPoint: "Dew"
        case .pressure: "Press"
        case .visibility: "Vis"
        case .cloudCover: "Cloud"
        case .sun: "Sun"
        case .moon: "Moon"
        case .bestHour: "Best"
        case .bonxie: "Bonxie"
        case .airQuality: "AQI"
        }
    }

    // symbol is the metric's SF Symbol when the reading has no better one.
    var symbol: String {
        switch self {
        case .temperature: "thermometer.medium"
        case .feelsLike: "figure.stand"
        case .highLow: "arrow.up.arrow.down"
        case .condition: "cloud.sun.fill"
        case .rainNextHour: "umbrella.fill"
        case .rainChance: "cloud.rain.fill"
        case .uv: "sun.max.fill"
        case .wind: "wind"
        case .gusts: "wind.circle.fill"
        case .humidity: "humidity.fill"
        case .dewPoint: "drop.degreesign.fill"
        case .pressure: "gauge.with.dots.needle.bottom.50percent"
        case .visibility: "eye.fill"
        case .cloudCover: "cloud.fill"
        case .sun: "sunset.fill"
        case .moon: "moonphase.full.moon"
        case .bestHour: "figure.walk"
        case .bonxie: "bird.fill"
        case .airQuality: "aqi.medium"
        }
    }

    // chartRange is the fixed scale a chart of the metric draws on, nil when
    // the chart scales to its data.
    var chartRange: ClosedRange<Double>? {
        switch self {
        case .rainChance, .humidity, .cloudCover: 0...100
        case .uv: 0...11
        default: nil
        }
    }

    // barChart reports whether the metric charts as bars rather than a line.
    var barChart: Bool {
        switch self {
        case .rainChance, .rainNextHour, .uv: true
        default: false
        }
    }
}

// Moment is the weather at one entry's time: the observation while it is
// current, the forecast hour after that. Values the hour does not carry are nil.
struct Moment {
    // tempC is the temperature in Celsius.
    let tempC: Double
    // apparentC is the feels-like temperature in Celsius, nil when unknown.
    let apparentC: Double?
    // condition is the sky in words.
    let condition: String
    // night reports whether the sun is down.
    let night: Bool
    // uv is the UV index, nil when the hour has none.
    let uv: Double?
    // windKph is the sustained wind.
    let windKph: Double
    // gustKph is the gust speed, nil when the hour has none.
    let gustKph: Double?
    // windDirDeg is where the wind blows from, nil when unknown.
    let windDirDeg: Int?
    // humidity is the relative humidity in percent, nil when unknown.
    let humidity: Int?
    // dewPointC is the dew point in Celsius, nil when unknown.
    let dewPointC: Double?
    // pressureHPa is the sea-level pressure, nil when unknown.
    let pressureHPa: Double?
    // cloudCover is the sky covered in percent, nil when unknown.
    let cloudCover: Int?
    // precipProb is the hour's chance of precipitation, nil when no forecast
    // hour covers the moment.
    let precipProb: Int?
    // hour is the forecast hour that covers the moment, nil when none does.
    let hour: HourlyPoint?

    // init reads the forecast at a moment.
    init(_ fc: Forecast, at date: Date) {
        let c = fc.current
        let h = fc.hourly.first { $0.time <= date && $0.time.addingTimeInterval(3600) > date }
        hour = h
        precipProb = h?.precipProb
        if date.timeIntervalSince(c.time) < 30 * 60 || h == nil {
            tempC = c.tempC
            apparentC = c.apparentTempC
            condition = c.condition
            night = !c.isDay
            uv = c.uvIndex
            windKph = c.windKph
            gustKph = c.windGustKph
            windDirDeg = c.windDirDeg
            humidity = c.humidity
            dewPointC = c.dewPointC
            pressureHPa = c.pressureHPa
            cloudCover = c.cloudCover
            return
        }
        let hr = h!
        tempC = hr.tempC
        apparentC = hr.apparentTempC
        condition = hr.condition
        night = isNight(hr.time, daily: fc.daily)
        uv = hr.uvIndex
        windKph = hr.windKph
        gustKph = hr.windGustKph
        windDirDeg = hr.windDirDeg
        humidity = hr.humidity
        dewPointC = hr.dewPointC
        pressureHPa = hr.pressureHPa
        cloudCover = hr.cloudCover
    }

    // symbol is the SF Symbol for the sky.
    var symbol: String { conditionSymbol(condition, night: night) }
}

// MetricGauge is a reading's place on a scale, for the gauge shapes.
struct MetricGauge: Equatable {
    // fraction is the reading's place on the scale, from 0 to 1.
    let fraction: Double
    // low labels the scale's start, nil for none.
    let low: String?
    // high labels the scale's end, nil for none.
    let high: String?
    // stops are the scale's colors from start to end, for full color faces.
    let stops: [Color]
}

// MetricReading is one metric read from the forecast at a moment, in every
// length a complication shape needs.
struct MetricReading {
    // metric is what was read.
    let metric: WeatherMetric
    // label is the short tag, which a few metrics change with the data, e.g.
    // "Sunset" or "Sunrise".
    let label: String
    // value is the reading with its unit, e.g. "12 mph".
    let value: String
    // short is the reading for a circle's middle, at most a few characters.
    let short: String
    // unit is the small unit under a short value, nil when short carries it.
    let unit: String?
    // detail is a second line from the same data, nil when there is none.
    let detail: String?
    // corner is the curved text for a corner slot without a gauge.
    let corner: String
    // inline is the reading as one line of text, e.g. "Feels like 70°".
    let inline: String
    // inlineShort is a shorter line for a narrow inline slot, keeping what
    // matters most, nil when inline is the shortest there is.
    var inlineShort: String? = nil
    // symbol is the SF Symbol for the reading.
    let symbol: String
    // tint is the reading's color on a full color face.
    let tint: Color
    // gauge is the reading's place on a scale, nil when it has none.
    let gauge: MetricGauge?
    // windFrom is where the wind blows from in degrees, for the wind arrow.
    var windFrom: Int? = nil
    // art is Bonxie's tile asset for the moment, nil for other metrics.
    var art: String? = nil
    // precip names what falls in one word, e.g. "Rain" or "Snow", for the
    // rain metrics, nil for the others.
    var precip: String? = nil
    // heading replaces the metric's title over the reading, nil to keep it.
    var heading: String? = nil
    // spoken is what VoiceOver reads for the whole complication, nil to read its parts.
    var spoken: String? = nil
}

// MetricPoint is one point of a metric's chart.
struct MetricPoint: Identifiable, Equatable {
    // time is the start of the point's hour or minute.
    let time: Date
    // value is the metric in display units.
    let value: Double
    var id: Date { time }
}

// MetricReader reads metrics from a forecast. It takes the units as an
// argument so tests can pin them; callers pass imperialUnits().
enum MetricReader {
    // uvHigh is the WHO index from which the sun counts as high.
    static let uvHigh = 6.0

    // read returns a metric at a moment, nil when the forecast lacks it.
    static func read(_ m: WeatherMetric, _ fc: Forecast, at date: Date,
                     imperial: Bool = imperialUnits()) -> MetricReading? {
        let mo = Moment(fc, at: date)
        let day = today(fc, at: date)
        let u = Units(imperial: imperial)
        switch m {
        case .temperature:
            let t = u.temp(mo.tempC)
            return MetricReading(
                metric: m, label: m.label, value: t, short: t, unit: nil,
                detail: day.map { "H \(u.temp($0.highC))  L \(u.temp($0.lowC))" },
                corner: mo.condition, inline: "\(t) \(mo.condition)", symbol: mo.symbol,
                tint: tempColor(mo.tempC), gauge: day.map { dayGauge(mo.tempC, $0, u) })
        case .feelsLike:
            guard let a = mo.apparentC else { return nil }
            let t = u.temp(a)
            return MetricReading(
                metric: m, label: m.label, value: t, short: t, unit: nil,
                detail: "Actual \(u.temp(mo.tempC))", corner: "Feels like",
                inline: "Feels like \(t)", symbol: m.symbol, tint: tempColor(a),
                gauge: day.map { dayGauge(a, $0, u) })
        case .highLow:
            guard let day else { return nil }
            let hl = "\(u.temp(day.highC)) / \(u.temp(day.lowC))"
            return MetricReading(
                metric: m, label: m.label, value: hl, short: u.temp(mo.tempC), unit: nil,
                detail: "Now \(u.temp(mo.tempC))", corner: hl,
                inline: "H \(u.temp(day.highC)) L \(u.temp(day.lowC))", symbol: m.symbol,
                tint: tempColor(mo.tempC), gauge: dayGauge(mo.tempC, day, u))
        case .condition:
            return MetricReading(
                metric: m, label: m.label, value: mo.condition, short: u.temp(mo.tempC), unit: nil,
                detail: u.temp(mo.tempC), corner: mo.condition,
                inline: "\(mo.condition), \(u.temp(mo.tempC))", symbol: mo.symbol,
                tint: tempColor(mo.tempC), gauge: nil)
        case .rainNextHour:
            return rainNextHour(fc, at: date)
        case .rainChance:
            guard let p = mo.precipProb else { return nil }
            let peak = fc.hourly.filter { $0.time.addingTimeInterval(3600) > date }.prefix(12)
                .max { $0.precipProb < $1.precipProb }
            var detail = peak.map { $0.precipProb > p ? "Peak \($0.precipProb)% at \($0.time.placeHour)" : "Highest of the next 12 hours" }
            let what = Nowcast.word(fc, now: date).lowercased()
            let tag = Nowcast.tag(fc, now: date)
            switch Nowcast.outlook(fc, now: date) {
            case .starts, .falling:
                detail = "Minute forecast shows \(what) this hour"
            case .dry, .unknown:
                break
            }
            return MetricReading(
                metric: m, label: m.label, value: "\(p)%", short: "\(p)%", unit: nil, detail: detail,
                corner: "Chance of \(tag.lowercased())", inline: "Chance of \(tag.lowercased()) \(p)%", symbol: m.symbol,
                tint: Theme.rain, gauge: MetricGauge(fraction: Double(p) / 100, low: nil, high: nil,
                                                     stops: [Theme.rain.opacity(0.5), Theme.rain]),
                precip: tag)
        case .uv:
            guard let uv = mo.uv else { return nil }
            let n = Int(uv.rounded())
            let peak = peakUV(fc, at: date)
            var detail = uvWord(uv)
            if let peak, let pv = peak.uvIndex, Int(pv.rounded()) > n {
                detail += ", peak \(Int(pv.rounded())) at \(peak.time.placeHour)"
            }
            return MetricReading(
                metric: m, label: m.label, value: "\(n)", short: "\(n)", unit: nil, detail: detail,
                corner: "UV \(uvWord(uv))", inline: "UV \(n) \(uvWord(uv).lowercased())", symbol: m.symbol,
                tint: uvColor(uv), gauge: MetricGauge(fraction: min(uv, 11) / 11, low: nil, high: nil,
                                                      stops: uvStops))
        case .wind:
            let s = u.speed(mo.windKph)
            let dir = mo.windDirDeg.map(compass)
            var detail = [dir.map { "From \($0)" }, mo.gustKph.map { "gusts \(u.speedNumber($0))" }]
                .compactMap { $0 }.joined(separator: ", ")
            if detail.isEmpty { detail = "No direction" }
            return MetricReading(
                metric: m, label: m.label, value: s, short: u.speedNumber(mo.windKph), unit: u.speedUnit,
                detail: detail.prefix(1).uppercased() + detail.dropFirst(),
                corner: [dir, mo.gustKph.map { "gusts \(u.speedNumber($0))" }].compactMap { $0 }.joined(separator: " "),
                inline: ([s, dir].compactMap { $0 }.joined(separator: " ")) + (mo.gustKph.map { ", gusts \(u.speedNumber($0))" } ?? ""),
                inlineShort: mo.gustKph.map { "\(s), gusts \(u.speedNumber($0))" },
                symbol: m.symbol, tint: Theme.teal, gauge: nil, windFrom: mo.windDirDeg)
        case .gusts:
            guard let g = mo.gustKph else { return nil }
            let s = u.speed(g)
            return MetricReading(
                metric: m, label: m.label, value: s, short: u.speedNumber(g), unit: u.speedUnit,
                detail: "Wind \(u.speed(mo.windKph))", corner: "Gusts", inline: "Gusts \(s)",
                symbol: m.symbol, tint: Theme.teal, gauge: nil, windFrom: nil)
        case .humidity:
            guard let h = mo.humidity else { return nil }
            return MetricReading(
                metric: m, label: m.label, value: "\(h)%", short: "\(h)%", unit: nil,
                detail: mo.dewPointC.map { "Dew point \(u.temp($0))" }, corner: "Humidity",
                inline: "Humidity \(h)%", symbol: m.symbol, tint: Theme.teal,
                gauge: MetricGauge(fraction: Double(h) / 100, low: nil, high: nil, stops: [Theme.teal.opacity(0.5), Theme.teal]))
        case .dewPoint:
            guard let d = mo.dewPointC else { return nil }
            let t = u.temp(d)
            return MetricReading(
                metric: m, label: m.label, value: t, short: t, unit: nil,
                detail: mo.humidity.map { "Humidity \($0)%" }, corner: "Dew point",
                inline: "Dew point \(t)", symbol: m.symbol, tint: Theme.teal, gauge: nil)
        case .pressure:
            guard let p = mo.pressureHPa else { return nil }
            let trend = pressureTrend(fc, at: date)
            let num = u.pressureNumber(p)
            return MetricReading(
                metric: m, label: m.label, value: "\(num) \(u.pressureUnit)", short: num, unit: u.pressureUnit,
                detail: trend, corner: trend ?? "Pressure",
                inline: "\(num) \(u.pressureUnit)" + (trend.map { ", \($0.lowercased())" } ?? ""),
                symbol: m.symbol, tint: Theme.violet, gauge: nil)
        case .visibility:
            let v = fc.current.visibilityKm
            let num = u.distanceNumber(v)
            return MetricReading(
                metric: m, label: m.label, value: "\(num) \(u.distanceUnit)", short: num, unit: u.distanceUnit,
                detail: "As of \(fc.current.time.placeTime)", corner: "Visibility",
                inline: "Visibility \(num) \(u.distanceUnit)", symbol: m.symbol, tint: Theme.muted, gauge: nil)
        case .cloudCover:
            guard let c = mo.cloudCover else { return nil }
            return MetricReading(
                metric: m, label: m.label, value: "\(c)%", short: "\(c)%", unit: nil, detail: mo.condition,
                corner: "Cloud cover", inline: "Cloud cover \(c)%", symbol: m.symbol, tint: Theme.muted,
                gauge: MetricGauge(fraction: Double(c) / 100, low: nil, high: nil, stops: [Theme.muted.opacity(0.5), Theme.muted]))
        case .sun:
            return sun(fc, at: date)
        case .moon:
            guard let moon = fc.moon else { return nil }
            let lit = Int((moon.illumination * 100).rounded())
            return MetricReading(
                metric: m, label: m.label, value: moon.name, short: "\(lit)%", unit: nil, detail: "\(lit)% lit",
                corner: moon.name, inline: "\(moon.name), \(lit)% lit", symbol: moonSymbol(moon.index),
                tint: Color(white: 0.9), gauge: nil)
        case .bestHour:
            guard let best = FlightPlan.bestHour(for: fc, now: date) else {
                // Say no daylight is left only when the forecast shows it:
                // the day's sunset is known and passed, or the hours reach it.
                guard let day = today(fc, at: date), day.sunset > day.sunrise,
                      date >= day.sunset || fc.hourly.contains(where: { $0.time >= day.sunset }) else { return nil }
                return MetricReading(
                    metric: m, label: m.label, value: "No daylight left", short: "None", unit: nil,
                    detail: nil, corner: "No daylight left", inline: "No daylight left today",
                    symbol: "moon.zzz.fill", tint: Theme.muted, gauge: nil)
            }
            let hour = best.at.placeHour
            if let trouble = best.trouble {
                let value = trouble.staysIn ? trouble.title : hour
                let line = trouble.staysIn ? best.headline : "\(trouble.label) \(hour), \(trouble.detail)"
                return MetricReading(
                    metric: m, label: trouble.label, value: value,
                    short: trouble.staysIn ? value : hour.replacingOccurrences(of: " ", with: ""), unit: nil,
                    detail: trouble.detail, corner: trouble.staysIn ? value : "\(hour), \(trouble.chance)%",
                    inline: line, inlineShort: trouble.staysIn ? value : "\(trouble.label) \(hour)",
                    symbol: best.icon, tint: trouble.tint, gauge: nil, heading: trouble.label, spoken: line)
            }
            return MetricReading(
                metric: m, label: m.label, value: hour, short: hour.replacingOccurrences(of: " ", with: ""), unit: nil,
                detail: best.detail ?? best.title, corner: "Best \(hour)", inline: "Best hour \(hour)", symbol: m.symbol,
                tint: Theme.accent, gauge: nil)
        case .airQuality:
            guard let air = AirReads.air(fc, at: date) else { return nil }
            let word = air.category
            return MetricReading(
                metric: m, label: m.label, value: "\(air.usAqi) AQI", short: "\(air.usAqi)", unit: "AQI",
                detail: word, corner: "Air \(word.lowercased())", inline: "AQI \(air.usAqi) \(word.lowercased())",
                symbol: m.symbol, tint: airColor(air.usAqi),
                gauge: MetricGauge(fraction: min(Double(air.usAqi), 300) / 300, low: nil, high: nil, stops: AirReads.airStops))
        case .bonxie:
            let art = date.timeIntervalSince(fc.current.time) < 30 * 60 || mo.hour == nil
                ? BonxieArt.asset(for: fc.current) : BonxieArt.asset(for: mo.hour!, daily: fc.daily)
            let dressed = BonxieArt.dressedFor(art)
            return MetricReading(
                metric: m, label: m.label, value: dressed, short: u.temp(mo.tempC), unit: nil,
                detail: "\(u.temp(mo.tempC)) \(mo.condition)", corner: dressed,
                inline: "Bonxie: \(dressed.lowercased())", symbol: m.symbol, tint: Theme.accent, gauge: nil,
                art: art)
        }
    }

    // series returns a metric's chart from a moment over the next hours, nil
    // when the metric has no series or the forecast has too few points. Rain
    // next hour charts the minute nowcast instead.
    static func series(_ m: WeatherMetric, _ fc: Forecast, from date: Date, hours: Int = 12,
                       imperial: Bool = imperialUnits()) -> [MetricPoint]? {
        let u = Units(imperial: imperial)
        if m == .rainNextHour {
            let pts = Nowcast.series(fc, now: date).map { MetricPoint(time: $0.time, value: $0.mmPerHour) }
            return pts.count >= 10 ? pts : nil
        }
        let value: (HourlyPoint) -> Double?
        switch m {
        case .temperature, .highLow: value = { u.tempValue($0.tempC) }
        case .feelsLike: value = { $0.apparentTempC.map(u.tempValue) }
        case .rainChance: value = { Double($0.precipProb) }
        case .uv: value = { $0.uvIndex }
        case .wind: value = { u.speedValue($0.windKph) }
        case .gusts: value = { $0.windGustKph.map(u.speedValue) }
        case .humidity: value = { $0.humidity.map(Double.init) }
        case .dewPoint: value = { $0.dewPointC.map(u.tempValue) }
        case .pressure: value = { $0.pressureHPa.map(u.pressureValue) }
        case .cloudCover: value = { $0.cloudCover.map(Double.init) }
        default: return nil
        }
        let pts = fc.hourly.filter { $0.time.addingTimeInterval(3600) > date }.prefix(hours)
            .compactMap { h in value(h).map { MetricPoint(time: h.time, value: $0) } }
        return pts.count >= 3 ? pts : nil
    }

    // rainNextHour reads the nowcast: the countdown to rain, or to its stop,
    // or the dry stretch, nil when the place has no nowcast.
    private static func rainNextHour(_ fc: Forecast, at date: Date) -> MetricReading? {
        let outlook = Nowcast.outlook(fc, now: date)
        guard outlook != .unknown, let line = Nowcast.short(fc, now: date) else { return nil }
        let short: String
        let detail: String?
        let gauge: MetricGauge?
        let wet: Bool
        switch outlook {
        case .starts(let at, _):
            let mins = Nowcast.minutesUntil(at, now: date)
            short = "\(mins)m"
            detail = "Starts \(at.placeTime)"
            gauge = MetricGauge(fraction: Double(60 - min(mins, 60)) / 60, low: nil, high: nil, stops: [Theme.rain])
            wet = true
        case .falling(let stops):
            if let stops {
                let mins = Nowcast.minutesUntil(stops, now: date)
                short = "\(mins)m"
                detail = "Stops \(stops.placeTime)"
                gauge = MetricGauge(fraction: Double(min(mins, 60)) / 60, low: nil, high: nil, stops: [Theme.rain])
            } else {
                short = "Now"
                detail = Nowcast.reach(fc, now: date).map { "Through \($0.placeTime)" }
                gauge = MetricGauge(fraction: 1, low: nil, high: nil, stops: [Theme.rain])
            }
            wet = true
        case .dry(let through):
            short = "Dry"
            detail = "Through \(through.placeTime)"
            gauge = nil
            wet = false
        case .unknown:
            return nil
        }
        let tag = Nowcast.tag(fc, now: date)
        return MetricReading(
            metric: .rainNextHour, label: tag, value: line, short: short, unit: nil, detail: detail,
            corner: Nowcast.compact(fc, now: date, corner: true) ?? line, inline: line,
            inlineShort: Nowcast.compact(fc, now: date), symbol: wet ? "umbrella.fill" : "umbrella", tint: Theme.rain, gauge: gauge,
            precip: tag)
    }

    // sun reads the next sunrise or sunset after a moment, with the day's
    // progress as the gauge while the sun is up.
    private static func sun(_ fc: Forecast, at date: Date) -> MetricReading? {
        guard let next = SunEvent.next(fc, after: date) else { return nil }
        let word = next.rise ? "Sunrise" : "Sunset"
        let time = next.at.placeTime
        var gauge: MetricGauge?
        var detail: String?
        if let day = SunEvent.daylight(fc, at: date) {
            let len = day.end.timeIntervalSince(day.start)
            if !next.rise, len > 0 {
                gauge = MetricGauge(
                    fraction: min(1, max(0, date.timeIntervalSince(day.start) / len)),
                    low: day.start.placeHourMinute, high: day.end.placeHourMinute, stops: [Theme.amber.opacity(0.6), Theme.amber])
            }
            detail = "Daylight \(durationLabel(len))"
        }
        return MetricReading(
            metric: .sun, label: word, value: time, short: next.at.placeHourMinute, unit: nil, detail: detail,
            corner: "\(word) \(time)", inline: "\(word) \(time)",
            symbol: next.rise ? "sunrise.fill" : "sunset.fill", tint: Theme.amber, gauge: gauge)
    }

    // dayGauge places a temperature between the day's low and high, widened
    // to take a reading outside them.
    private static func dayGauge(_ c: Double, _ day: DailyPoint, _ u: Units) -> MetricGauge {
        let lo = min(day.lowC, c)
        let hi = max(day.highC, c)
        return MetricGauge(
            fraction: GaugeMath.fraction(c, from: lo, to: hi), low: u.tempNumber(lo),
            high: u.tempNumber(hi), stops: [tempColor(lo), tempColor(hi)])
    }

    // peakUV is the hour with the highest UV left today, nil when none is left.
    static func peakUV(_ fc: Forecast, at date: Date) -> HourlyPoint? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = PlaceClock.zone
        return fc.hourly
            .filter { $0.time.addingTimeInterval(3600) > date && cal.isDate($0.time, inSameDayAs: date) && $0.uvIndex != nil }
            .max { ($0.uvIndex ?? 0) < ($1.uvIndex ?? 0) }
    }

    // pressureTrend reads the forecast pressure three hours on: "Rising" or
    // "Falling" past a 1 hPa change, "Steady" inside it, nil without data.
    static func pressureTrend(_ fc: Forecast, at date: Date) -> String? {
        let ahead = fc.hourly.filter { $0.time.addingTimeInterval(3600) > date }
        guard let now = ahead.first?.pressureHPa, ahead.count > 3, let later = ahead[3].pressureHPa else { return nil }
        let d = later - now
        return d >= 1 ? "Rising" : d <= -1 ? "Falling" : "Steady"
    }

    // durationLabel renders a span like "8h 42m".
    static func durationLabel(_ t: TimeInterval) -> String {
        let mins = Int((t / 60).rounded())
        return "\(mins / 60)h \(mins % 60)m"
    }

    // moonSymbol is the SF Symbol for a phase octant, new moon first, in
    // the inverse drawing made for dark backgrounds, where the lit part is
    // the filled part.
    static func moonSymbol(_ index: Int) -> String {
        let names = [
            "moonphase.new.moon", "moonphase.waxing.crescent", "moonphase.first.quarter",
            "moonphase.waxing.gibbous", "moonphase.full.moon", "moonphase.waning.gibbous",
            "moonphase.last.quarter", "moonphase.waning.crescent",
        ]
        return names[((index % 8) + 8) % 8] + ".inverse"
    }

    // uvStops are the WHO colors at each whole index from 0 to 11, so a
    // gauge's color under a reading is the reading's category color.
    static let uvStops: [Color] = (0...11).map { uvColor(Double($0)) }

    // uvColor is the WHO color for a UV index, the one UV scale every view
    // in the app draws with.
    static func uvColor(_ uv: Double) -> Color {
        switch Int(uv.rounded()) {
        case ...2: .green
        case 3...5: .yellow
        case 6...7: .orange
        case 8...10: .red
        default: .purple
        }
    }
}

// Units formats values in the chosen measurement system.
struct Units {
    // imperial picks Fahrenheit, mph, inHg, and miles over Celsius, km/h,
    // hPa, and kilometers.
    let imperial: Bool

    // tempValue converts Celsius to the display scale.
    func tempValue(_ c: Double) -> Double { imperial ? c * 1.8 + 32 : c }
    // tempNumber is a rounded display temperature without the degree sign.
    func tempNumber(_ c: Double) -> String { "\(Int(tempValue(c).rounded()))" }
    // temp is a rounded display temperature, e.g. "72°".
    func temp(_ c: Double) -> String { tempNumber(c) + "°" }
    // speedValue converts km/h to the display scale.
    func speedValue(_ kph: Double) -> Double { imperial ? kph * 0.621371 : kph }
    // speedNumber is a rounded display speed without its unit.
    func speedNumber(_ kph: Double) -> String { "\(Int(speedValue(kph).rounded()))" }
    // speedUnit is the speed unit's label.
    var speedUnit: String { imperial ? "mph" : "km/h" }
    // speed is a display speed with its unit, e.g. "12 mph".
    func speed(_ kph: Double) -> String { "\(speedNumber(kph)) \(speedUnit)" }
    // pressureValue converts hPa to the display scale.
    func pressureValue(_ hPa: Double) -> Double { imperial ? hPa * 0.02953 : hPa }
    // pressureNumber is a display pressure: two decimals in inHg, whole hPa.
    func pressureNumber(_ hPa: Double) -> String {
        imperial ? String(format: "%.2f", pressureValue(hPa)) : "\(Int(hPa.rounded()))"
    }
    // pressureUnit is the pressure unit's label.
    var pressureUnit: String { imperial ? "inHg" : "hPa" }
    // distanceNumber is a display distance, with a decimal under ten.
    func distanceNumber(_ km: Double) -> String {
        let v = imperial ? km * 0.621371 : km
        return v < 10 ? String(format: "%.1f", v) : "\(Int(v.rounded()))"
    }
    // distanceUnit is the distance unit's label.
    var distanceUnit: String { imperial ? "mi" : "km" }
}

// SunEvent finds sunrises and sunsets in the daily forecast.
enum SunEvent {
    // next is the first sunrise or sunset after a moment, nil when the daily
    // forecast has none ahead. A polar day or night has no sunrise or sunset,
    // which the forecast marks with both at the day's start, so those days
    // are passed over.
    static func next(_ fc: Forecast, after date: Date) -> (at: Date, rise: Bool)? {
        fc.daily.filter { $0.sunset > $0.sunrise }.flatMap { [($0.sunrise, true), ($0.sunset, false)] }
            .filter { $0.0 > date }
            .min { $0.0 < $1.0 }
            .map { (at: $0.0, rise: $0.1) }
    }

    // daylight is the day's sunrise to sunset around a moment: today's while
    // the sun is up or still to rise, nil when the forecast lacks the day.
    static func daylight(_ fc: Forecast, at date: Date) -> DateInterval? {
        guard let day = today(fc, at: date), day.sunset > day.sunrise else { return nil }
        return DateInterval(start: day.sunrise, end: day.sunset)
    }
}

extension Date {
    // placeHourMinute is the clock time without the day period, like "4:52",
    // or "16:52" where the clock runs to 24 hours.
    var placeHourMinute: String {
        String(placeTime.prefix { $0.isNumber || $0 == ":" || $0 == "." })
    }
}

extension BonxieArt {
    // dressedFor names what Bonxie's tile shows, from its asset name, so a
    // complication says the same thing the picture does.
    static func dressedFor(_ asset: String?) -> String {
        switch asset {
        case "BonxieRainTile": "Dressed for rain"
        case "BonxieColdTile": "Bundled for the cold"
        case "BonxieHotTile": "Dressed for the heat"
        case "BonxieFogTile": "Out in the fog"
        case "BonxieClearTile": "Out for the day"
        case "BonxieNightTile": "Settled in for the night"
        default: "Sheltering from the storm"
        }
    }
}

// today returns the daily point for a moment's day in the place's zone.
func today(_ fc: Forecast, at date: Date) -> DailyPoint? {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = PlaceClock.zone
    return fc.daily.first { cal.isDate($0.date, inSameDayAs: date) } ?? fc.daily.first
}

// compass names a wind direction in eight points.
func compass(_ deg: Int) -> String {
    let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
    return names[Int((Double(((deg % 360) + 360) % 360) / 45).rounded()) % 8]
}

// uvWord is the WHO category for a UV index.
func uvWord(_ uv: Double) -> String {
    switch Int(uv.rounded()) {
    case ...2: return "Low"
    case 3...5: return "Moderate"
    case 6...7: return "High"
    case 8...10: return "Very high"
    default: return "Extreme"
    }
}

// AirReads picks the air quality reading that holds at a moment. The phone
// sends it with the forecast, so they can be older than it, and
// a reading that no longer holds shows nothing rather than an old number.
enum AirReads {
    // airFreshFor is how long an air quality reading holds.
    static let airFreshFor: TimeInterval = 6 * 3600

    // airStops are the US AQI category colors every 10 points from 0 to 300,
    // so a gauge's color under a reading is the reading's category color.
    static let airStops: [Color] = stride(from: 0, through: 300, by: 10).map { airColor($0) }

    // attach returns a forecast carrying the air read, the one it had when
    // the read is missing.
    static func attach(_ fc: Forecast, air: AirQuality?) -> Forecast {
        var out = fc
        out.air = air ?? fc.air
        return out
    }

    // carry keeps the air read of the last forecast on a fresh one the
    // watch fetched itself, which has none, when it is for about the same
    // place and the read still holds.
    static func carry(into fc: Forecast, from old: Forecast?, near: Bool, now: Date) -> Forecast {
        guard let old, near else { return fc }
        var out = fc
        if out.air == nil, air(old, at: now) != nil { out.air = old.air }
        return out
    }

    // air returns the air quality reading when it was taken within six hours
    // of the moment, nil otherwise.
    static func air(_ fc: Forecast, at date: Date) -> AirQuality? {
        guard let a = fc.air, abs(date.timeIntervalSince(a.time)) < airFreshFor else { return nil }
        return a
    }
}

// severityColor maps a warning's NWS severity to the shared color language.
func severityColor(_ severity: String) -> Color {
    switch severity {
    case "Extreme", "Severe": return Theme.warn
    case "Moderate": return Theme.amber
    default: return Theme.muted
    }
}

// airColor maps a US AQI value to its standard category color.
func airColor(_ aqi: Int) -> Color {
    switch aqi {
    case ...50: return Color(red: 0.247, green: 0.714, blue: 0.545)
    case ...100: return Color(red: 0.878, green: 0.69, blue: 0.251)
    case ...150: return Color(red: 0.878, green: 0.525, blue: 0.251)
    case ...200: return Color(red: 0.839, green: 0.329, blue: 0.329)
    case ...300: return Color(red: 0.608, green: 0.427, blue: 0.839)
    default: return Color(red: 0.68, green: 0.3, blue: 0.3)
    }
}
