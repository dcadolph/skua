import Foundation
import SwiftUI

// GaugeMath holds the arithmetic the gauges share.
enum GaugeMath {
    // fraction places a value on a scale from 0 to 1, held at the scale's
    // ends, and 0 when the scale has no span or the value is not a number.
    static func fraction(_ v: Double, from lo: Double, to hi: Double) -> Double {
        guard hi > lo, v.isFinite else { return 0 }
        return min(1, max(0, (v - lo) / (hi - lo)))
    }

    // fit widens a scale to take a value outside it, rounding the new end out
    // to a step, so a gauge never pins a reading its end labels do not cover.
    static func fit(_ s: ClosedRange<Double>, _ v: Double, step: Double) -> ClosedRange<Double> {
        guard v.isFinite, step > 0 else { return s }
        let lo = v < s.lowerBound ? (v / step).rounded(.down) * step : s.lowerBound
        let hi = v > s.upperBound ? (v / step).rounded(.up) * step : s.upperBound
        return lo...hi
    }
}

// GaugeScale holds the fixed scales, in the forecast's own units. The
// temperature scales are not here: they run from the day's low to its high.
enum GaugeScale {
    // percent is the scale for chances, humidity, cloud cover, and the moon.
    static let percent = 0.0...100.0
    // uv is the UV index scale, where 11 and up is extreme.
    static let uv = 0.0...11.0
    // windKph is the wind and gust scale, calm to about 50 mph.
    static let windKph = 0.0...80.0
    // dewPointC is the dew point scale, dry air to oppressive, 32 to 75 °F.
    static let dewPointC = 0.0...24.0
    // pressureHPa is the sea-level pressure scale, deep low to strong high.
    static let pressureHPa = 980.0...1040.0
    // visibilityKm is the visibility scale, none to ten miles.
    static let visibilityKm = 0.0...16.1
    // rainMinutes is the rain countdown scale, the next hour.
    static let rainMinutes = 0.0...60.0
    // aqi is the US air quality index scale, good to very unhealthy.
    static let aqi = 0.0...300.0
}

// GaugeReading is one metric placed on its scale, for a ring, an arc, or a bar.
struct GaugeReading: Equatable {
    // metric is what was read.
    let metric: WeatherMetric
    // fraction is the reading's place on the scale, from 0 to 1, nil when
    // the forecast lacks the scale, which draws an empty track.
    let fraction: Double?
    // value is the reading for a gauge's middle, at most a few characters.
    let value: String
    // unit is the small unit beside a value, nil when the value carries it.
    let unit: String?
    // tag is the short label, e.g. "Humid" or "Sunset".
    let tag: String
    // low labels the scale's start.
    let low: String
    // high labels the scale's end.
    let high: String
    // symbol is the SF Symbol for the reading.
    let symbol: String
    // tint is the reading's color on a full color face.
    let tint: Color
    // stops are the scale's colors from start to end, all opaque so a tinted
    // face keeps the whole fill.
    let stops: [Color]
}

// GaugeReader places a metric on its scale. It reads the same forecast values
// MetricReader does, and is nil when the metric has no scale or the forecast
// lacks the value.
enum GaugeReader {
    // read returns a metric on its scale at a moment.
    static func read(_ m: WeatherMetric, _ fc: Forecast, at date: Date,
                     imperial: Bool = imperialUnits()) -> GaugeReading? {
        guard m.ranged, let r = MetricReader.read(m, fc, at: date, imperial: imperial) else { return nil }
        let mo = Moment(fc, at: date)
        let u = Units(imperial: imperial)

        // make builds the reading from the metric's text and a place on a
        // scale, nil for a value whose scale is unknown.
        func make(_ fraction: Double?, _ low: String, _ high: String, _ stops: [Color],
                  value: String? = nil, tag: String? = nil) -> GaugeReading {
            GaugeReading(
                metric: m, fraction: fraction, value: value ?? r.short, unit: r.unit, tag: tag ?? r.label,
                low: low, high: high, symbol: r.symbol, tint: r.tint, stops: stops)
        }
        // percent builds a reading on the 0 to 100 scale.
        func percent(_ v: Double, _ stops: [Color]) -> GaugeReading {
            make(GaugeMath.fraction(v, from: 0, to: 100), "0", "100", stops)
        }
        // onDay places a temperature between the day's low and high, widened
        // to take a reading outside them, e.g. a feels-like colder than the
        // low. Without the day's range it keeps the value on an empty track.
        func onDay(_ c: Double) -> GaugeReading? {
            guard let day = today(fc, at: date), day.highC > day.lowC else {
                return make(nil, "", "", [tempColor(c)])
            }
            let lo = min(day.lowC, c)
            let hi = max(day.highC, c)
            return make(
                GaugeMath.fraction(c, from: lo, to: hi), u.tempNumber(lo), u.tempNumber(hi),
                [tempColor(lo), tempColor((lo + hi) / 2), tempColor(hi)])
        }
        // scaled places a value on a fixed scale in display units, widened to
        // a step past the value when it falls outside, with the ends labeled.
        func scaled(_ v: Double, _ s: ClosedRange<Double>, step: Double, _ stops: [Color],
                    label: (Double) -> String) -> GaugeReading {
            let f = GaugeMath.fit(s, v, step: step)
            return make(GaugeMath.fraction(v, from: f.lowerBound, to: f.upperBound),
                        label(f.lowerBound), label(f.upperBound), stops)
        }
        // whole labels a scale end as a whole number.
        func whole(_ v: Double) -> String { "\(Int(v.rounded()))" }
        // speed places a wind speed on the wind scale.
        func speed(_ kph: Double) -> GaugeReading {
            let s = GaugeScale.windKph
            return scaled(u.speedValue(kph), u.speedValue(s.lowerBound).rounded()...u.speedValue(s.upperBound).rounded(),
                          step: 10, [Theme.teal, Theme.yellow, Theme.warn], label: whole)
        }

        switch m {
        case .temperature:
            return onDay(mo.tempC)
        case .feelsLike:
            return mo.apparentC.flatMap(onDay)
        case .rainNextHour:
            return rain(fc, at: date, make: make)
        case .rainChance:
            return mo.precipProb.map {
                make(GaugeMath.fraction(Double($0), from: 0, to: 100), "0", "100", [Theme.cyan, Theme.rain, Theme.blue],
                     tag: r.precip ?? "Rain")
            }
        case .uv:
            let s = GaugeScale.uv
            return mo.uv.map {
                make(GaugeMath.fraction($0, from: s.lowerBound, to: s.upperBound), "0", $0.rounded() > s.upperBound ? "11+" : "11",
                     MetricReader.uvStops)
            }
        case .wind:
            return speed(mo.windKph)
        case .gusts:
            return mo.gustKph.map(speed)
        case .humidity:
            return mo.humidity.map { percent(Double($0), [Theme.green, Theme.teal]) }
        case .dewPoint:
            let s = GaugeScale.dewPointC
            return mo.dewPointC.map {
                scaled(u.tempValue($0), u.tempValue(s.lowerBound)...u.tempValue(s.upperBound), step: 5,
                       [Theme.green, Theme.yellow, Theme.amber, Theme.warn], label: whole)
            }
        case .pressure:
            let s = GaugeScale.pressureHPa
            return mo.pressureHPa.map {
                scaled(u.pressureValue($0), u.pressureValue(s.lowerBound)...u.pressureValue(s.upperBound),
                       step: u.imperial ? 0.5 : 10, [Theme.purple, Theme.violet],
                       label: { u.imperial ? String(format: "%.2f", $0) : whole($0) })
            }
        case .visibility:
            let s = GaugeScale.visibilityKm
            return make(
                GaugeMath.fraction(fc.current.visibilityKm, from: s.lowerBound, to: s.upperBound),
                "0", u.distanceNumber(s.upperBound) + "+", [Theme.slate, Theme.text])
        case .cloudCover:
            return mo.cloudCover.map { percent(Double($0), [Theme.slate, Theme.text]) }
        case .sun:
            return sun(fc, at: date, make: make)
        case .moon:
            return fc.moon.map { percent($0.illumination * 100, [Color(white: 0.55), Color(white: 0.96)]) }
        case .airQuality:
            let s = GaugeScale.aqi
            return AirReads.air(fc, at: date).map {
                make(GaugeMath.fraction(Double($0.usAqi), from: s.lowerBound, to: s.upperBound), "0",
                     Double($0.usAqi) > s.upperBound ? "300+" : "300", AirReads.airStops)
            }
        case .highLow, .condition, .bestHour, .bonxie:
            return nil
        }
    }

    // Maker is the builder read hands its helpers.
    private typealias Maker = (Double, String, String, [Color], String?, String?) -> GaugeReading

    // rain reads the nowcast as a countdown: the ring fills as rain nears,
    // empties as falling rain runs out, and sits empty through a dry hour.
    private static func rain(_ fc: Forecast, at date: Date, make: Maker) -> GaugeReading? {
        let stops = [Theme.cyan, Theme.rain, Theme.blue]
        let what = Nowcast.tag(fc, now: date)
        switch Nowcast.outlook(fc, now: date) {
        case .starts(let at, _):
            let mins = Double(min(Nowcast.minutesUntil(at, now: date), 60))
            return make(GaugeMath.fraction(60 - mins, from: 0, to: 60), "60m", "0m", stops, nil, "\(what) in")
        case .falling(let until):
            guard let until else { return make(1, "0m", "60m", stops, nil, Nowcast.ongoing(what)) }
            let mins = Double(min(Nowcast.minutesUntil(until, now: date), 60))
            return make(GaugeMath.fraction(mins, from: 0, to: 60), "0m", "60m", stops, nil, "\(what) for")
        case .dry:
            return make(0, "60m", "0m", stops, nil, "Next hr")
        case .unknown:
            return nil
        }
    }

    // sun reads the sun's progress: sunrise to sunset while it is up, and
    // sunset to sunrise through the night, with the next one's time in the
    // middle.
    private static func sun(_ fc: Forecast, at date: Date, make: Maker) -> GaugeReading? {
        guard let next = SunEvent.next(fc, after: date) else { return nil }
        let time = next.at.placeHourMinute
        if !next.rise, let day = SunEvent.daylight(fc, at: date), day.start <= date {
            return make(
                GaugeMath.fraction(date.timeIntervalSince(day.start), from: 0, to: day.duration),
                day.start.placeHourMinute, day.end.placeHourMinute, [Theme.yellow, Theme.amber, Theme.accent],
                time, "Sunset")
        }
        guard next.rise, let set = SunEvent.lastSunset(fc, before: date) else { return nil }
        return make(
            GaugeMath.fraction(date.timeIntervalSince(set), from: 0, to: next.at.timeIntervalSince(set)),
            set.placeHourMinute, time, [Theme.purple, Theme.violet], time, "Sunrise")
    }
}

extension SunEvent {
    // lastSunset is the latest sunset at or before a moment, from yesterday
    // or the daily list. When the forecast holds neither, it is the next
    // sunset a day earlier, which is within two minutes of the real one.
    static func lastSunset(_ fc: Forecast, before date: Date) -> Date? {
        let known = ([fc.yesterday].compactMap { $0 } + fc.daily).map(\.sunset).filter { $0 <= date }.max()
        if let known, date.timeIntervalSince(known) < 86_400 { return known }
        guard let ahead = fc.daily.map(\.sunset).filter({ $0 > date }).min() else { return nil }
        let guess = ahead.addingTimeInterval(-86_400)
        return guess <= date ? guess : nil
    }
}

extension WeatherMetric {
    // ranged reports whether the metric sits on a scale, so a ring or a bar
    // can draw it.
    var ranged: Bool {
        switch self {
        case .highLow, .condition, .bestHour, .bonxie: false
        default: true
        }
    }

    // pictured reports whether the metric reads best as a symbol in a gauge's
    // middle, rather than as a number.
    var pictured: Bool { self == .condition || self == .moon || self == .bonxie }

    // ringChoices are the metrics a ring, an arc, or a bar can take.
    static let ringChoices: [WeatherMetric] = [
        .rainChance, .rainNextHour, .temperature, .feelsLike, .humidity, .uv, .wind, .gusts,
        .cloudCover, .sun, .moon, .dewPoint, .pressure, .visibility, .airQuality,
    ]

    // valueChoices are the metrics a middle value or a line of text can take.
    static let valueChoices: [WeatherMetric] = allCases.filter { $0 != .bonxie }
}

// DesignFamily is the complication shape a design is made for.
enum DesignFamily: String, Codable, CaseIterable, Sendable {
    case circular, corner, rectangular, inline

    // title names the shape, e.g. "Circular".
    var title: String {
        switch self {
        case .circular: "Circular"
        case .corner: "Corner"
        case .rectangular: "Rectangular"
        case .inline: "Inline"
        }
    }
}

// DesignSlot is one place in a template that takes a metric.
struct DesignSlot: Equatable {
    // title names the slot, e.g. "Outer ring".
    let title: String
    // ranged reports a slot that draws a scale, so it takes only metrics
    // that have one.
    let ranged: Bool
    // start is the metric a new design puts here.
    let start: WeatherMetric

    // choices are the metrics the slot offers.
    var choices: [WeatherMetric] { ranged ? WeatherMetric.ringChoices : WeatherMetric.valueChoices }
}

// DesignTemplate is a basic complication shape with slots to fill.
enum DesignTemplate: String, Codable, CaseIterable, Sendable {
    // rings is two three-quarter rings around a middle value.
    case rings
    // halves is two half rings over a middle value.
    case halves
    // twin is a left and a right arc beside a middle value.
    case twin
    // ring is one three-quarter ring around a middle value.
    case ring
    // half is one half ring over a middle value.
    case half
    // cornerGauge is a value in the corner with its gauge curved beside it.
    case cornerGauge
    // trio is three small ring gauges side by side.
    case trio
    // pair is two half rings side by side.
    case pair
    // gaugeText is one ring gauge beside lines of text.
    case gaugeText
    // bars is three bar gauges stacked.
    case bars
    // line is two values on one line of text.
    case line

    // family is the complication shape the template fills.
    var family: DesignFamily {
        switch self {
        case .rings, .halves, .twin, .ring, .half: .circular
        case .cornerGauge: .corner
        case .trio, .pair, .gaugeText, .bars: .rectangular
        case .line: .inline
        }
    }

    // title names the template.
    var title: String {
        switch self {
        case .rings: "Double ring"
        case .halves: "Double half ring"
        case .twin: "Side arcs"
        case .ring: "Ring"
        case .half: "Half ring"
        case .cornerGauge: "Corner gauge"
        case .trio: "Three gauges"
        case .pair: "Two half rings"
        case .gaugeText: "Gauge and text"
        case .bars: "Three bars"
        case .line: "Line of text"
        }
    }

    // about says what the template shows, in a sentence.
    var about: String {
        switch self {
        case .rings: "Two rings and a value in the middle."
        case .halves: "Two half rings over a value."
        case .twin: "An arc on each side of a value."
        case .ring: "One ring around a value."
        case .half: "One half ring over a value."
        case .cornerGauge: "A value in the corner with its gauge along the edge."
        case .trio: "Three ring gauges in a row."
        case .pair: "Two wide half rings."
        case .gaugeText: "One ring gauge beside a line of text."
        case .bars: "Three bars with their values."
        case .line: "Two values on one line."
        }
    }

    // slots are the template's places, in the order a design stores them.
    var slots: [DesignSlot] {
        switch self {
        case .rings, .halves:
            [DesignSlot(title: "Outer ring", ranged: true, start: .humidity),
             DesignSlot(title: "Inner ring", ranged: true, start: .uv),
             DesignSlot(title: "Middle value", ranged: false, start: .rainChance)]
        case .twin:
            [DesignSlot(title: "Left arc", ranged: true, start: .wind),
             DesignSlot(title: "Right arc", ranged: true, start: .gusts),
             DesignSlot(title: "Middle value", ranged: false, start: .wind)]
        case .ring, .half:
            [DesignSlot(title: "Ring", ranged: true, start: .rainChance),
             DesignSlot(title: "Middle value", ranged: false, start: .rainChance)]
        case .cornerGauge:
            [DesignSlot(title: "Gauge", ranged: true, start: .rainChance)]
        case .trio, .bars:
            [DesignSlot(title: "First gauge", ranged: true, start: .rainChance),
             DesignSlot(title: "Second gauge", ranged: true, start: .humidity),
             DesignSlot(title: "Third gauge", ranged: true, start: .uv)]
        case .pair:
            [DesignSlot(title: "Left gauge", ranged: true, start: .rainChance),
             DesignSlot(title: "Right gauge", ranged: true, start: .humidity)]
        case .gaugeText:
            [DesignSlot(title: "Gauge", ranged: true, start: .rainChance),
             DesignSlot(title: "Text line", ranged: false, start: .temperature)]
        case .line:
            [DesignSlot(title: "First value", ranged: false, start: .rainChance),
             DesignSlot(title: "Second value", ranged: false, start: .humidity)]
        }
    }

    // templates are the templates for a family, in the order the builder
    // lists them.
    static func templates(for family: DesignFamily) -> [DesignTemplate] {
        allCases.filter { $0.family == family }
    }
}

// Design is a template with a metric in each slot: everything a complication
// needs to draw itself.
struct Design: Codable, Equatable, Hashable, Sendable {
    // template is the shape.
    var template: DesignTemplate
    // slots are the metrics, in the template's slot order.
    var slots: [WeatherMetric]

    // init fills a template, fitting the metrics to its slots.
    init(_ template: DesignTemplate, _ slots: [WeatherMetric] = []) {
        self.template = template
        self.slots = Design.fit(slots, to: template)
    }

    // fit returns one metric per slot: the given one where it suits the
    // slot, and the slot's starting metric where it is missing or has no
    // scale for a slot that needs one.
    static func fit(_ slots: [WeatherMetric], to template: DesignTemplate) -> [WeatherMetric] {
        template.slots.enumerated().map { i, slot in
            guard i < slots.count, slot.choices.contains(slots[i]) else { return slot.start }
            return slots[i]
        }
    }

    // fitted is the design with every slot filled by a metric that suits it,
    // which guards a design decoded from an older or damaged save.
    var fitted: Design { Design(template, slots) }

    // metric is the metric in a slot.
    func metric(_ i: Int) -> WeatherMetric {
        let fit = Design.fit(slots, to: template)
        return fit[min(max(i, 0), fit.count - 1)]
    }

    // summary names the design's metrics once each, e.g. "Humidity, UV index,
    // Chance of rain".
    var summary: String {
        var seen: [WeatherMetric] = []
        for m in Design.fit(slots, to: template) where !seen.contains(m) { seen.append(m) }
        return seen.map(\.title).joined(separator: ", ")
    }

    // countsDown reports a design that counts down to rain, which needs the
    // five-minute timeline entries.
    var countsDown: Bool { slots.contains(.rainNextHour) }
}

// SavedDesign is a named design: one the person made, or a ready-made preset.
struct SavedDesign: Codable, Equatable, Hashable, Identifiable, Sendable {
    // id is the stable key: a UUID for a saved design, "preset." and a name
    // for a preset.
    let id: String
    // name is what the person called it.
    var name: String
    // design is what it draws.
    var design: Design

    // isPreset reports a ready-made design, which cannot be edited.
    var isPreset: Bool { id.hasPrefix("preset.") }
}

// DesignPresets are the ready-made designs every complication picker offers.
enum DesignPresets {
    // preset builds one.
    private static func preset(_ key: String, _ name: String, _ t: DesignTemplate,
                               _ slots: [WeatherMetric]) -> SavedDesign {
        SavedDesign(id: "preset." + key, name: name, design: Design(t, slots))
    }

    // all are the presets, grouped by family in picker order.
    static let all: [SavedDesign] = [
        preset("c.rain-humidity-uv", "Rain, humidity, UV", .halves, [.humidity, .uv, .rainChance]),
        preset("c.temp-rain", "Temperature and rain", .rings, [.temperature, .rainChance, .temperature]),
        preset("c.comfort", "Feels like and comfort", .rings, [.humidity, .dewPoint, .feelsLike]),
        preset("c.sky", "Sky, rain, cloud", .rings, [.rainChance, .cloudCover, .condition]),
        preset("c.wind", "Wind and gusts", .twin, [.wind, .gusts, .wind]),
        preset("c.sun-moon", "Sun and moon", .twin, [.sun, .moon, .sun]),
        preset("c.rain", "Chance of rain ring", .ring, [.rainChance, .rainChance]),
        preset("c.rain-hour", "Rain countdown ring", .ring, [.rainNextHour, .rainNextHour]),
        preset("c.daylight", "Daylight ring", .ring, [.sun, .sun]),
        preset("c.uv", "UV half ring", .half, [.uv, .uv]),
        preset("c.humidity", "Humidity half ring", .half, [.humidity, .humidity]),
        preset("c.air-uv", "Air and UV", .twin, [.airQuality, .uv, .airQuality]),
        preset("k.rain", "Chance of rain gauge", .cornerGauge, [.rainChance]),
        preset("k.temp", "Temperature gauge", .cornerGauge, [.temperature]),
        preset("k.humidity", "Humidity gauge", .cornerGauge, [.humidity]),
        preset("k.uv", "UV gauge", .cornerGauge, [.uv]),
        preset("k.wind", "Wind gauge", .cornerGauge, [.wind]),
        preset("k.daylight", "Daylight gauge", .cornerGauge, [.sun]),
        preset("k.cloud", "Cloud cover gauge", .cornerGauge, [.cloudCover]),
        preset("k.air", "Air quality gauge", .cornerGauge, [.airQuality]),
        preset("r.rain-humidity-uv", "Rain, humidity, UV", .trio, [.rainChance, .humidity, .uv]),
        preset("r.temp-wind-rain", "Temperature, wind, rain", .trio, [.temperature, .wind, .rainChance]),
        preset("r.rain-humidity", "Rain and humidity", .pair, [.rainChance, .humidity]),
        preset("r.wind", "Wind and gusts", .pair, [.wind, .gusts]),
        preset("r.sun-moon", "Sun and moon", .pair, [.sun, .moon]),
        preset("r.air-uv", "Air and UV", .pair, [.airQuality, .uv]),
        preset("r.rain-text", "Rain with temperature", .gaugeText, [.rainChance, .temperature]),
        preset("r.uv-text", "UV with sunset", .gaugeText, [.uv, .sun]),
        preset("r.temp-text", "Temperature with sky", .gaugeText, [.temperature, .condition]),
        preset("r.sky-bars", "Rain, cloud, humidity bars", .bars, [.rainChance, .cloudCover, .humidity]),
        preset("r.wind-bars", "Wind, gusts, UV bars", .bars, [.wind, .gusts, .uv]),
        preset("i.rain-humidity", "Rain and humidity", .line, [.rainChance, .humidity]),
        preset("i.temp-wind", "Temperature and wind", .line, [.temperature, .wind]),
        preset("i.uv-sun", "UV and sunset", .line, [.uv, .sun]),
        preset("i.feels-rain", "Feels like and rain", .line, [.feelsLike, .rainChance]),
        preset("i.air-uv", "Air and UV", .line, [.airQuality, .uv]),
    ]

    // presets are the presets for a family.
    static func presets(for family: DesignFamily) -> [SavedDesign] {
        all.filter { $0.design.template.family == family }
    }
}

// DesignStore keeps the designs the person made. The phone holds them and
// sends them to the watch, which keeps its copy in the App Group so the
// complications read the same list.
enum DesignStore {
    // key is the defaults key the list is stored under, as JSON.
    static let key = "skua.designs"

    // limit is the most designs kept, which bounds the list a picker shows
    // and what the phone sends.
    static let limit = 24

    // defaults is where the list lives: the App Group, where the watch's
    // complications and the phone's widgets read it.
    static var defaults: UserDefaults { SharedStore.defaults }

    // saved reads the person's designs, oldest first. A phone that kept them
    // in its own defaults moves them to the App Group on the first read.
    static func saved() -> [SavedDesign] {
        #if !os(watchOS)
        if defaults.data(forKey: key) == nil, let old = UserDefaults.standard.data(forKey: key) {
            defaults.set(old, forKey: key)
        }
        #endif
        return defaults.data(forKey: key).map(decode) ?? []
    }

    // save replaces the person's designs.
    static func save(_ list: [SavedDesign]) {
        defaults.set(encode(list), forKey: key)
    }

    // encode writes a list as JSON, dropping presets and anything past the
    // limit.
    static func encode(_ list: [SavedDesign]) -> Data {
        let own = list.filter { !$0.isPreset }.prefix(limit)
        return (try? JSONEncoder().encode(Array(own))) ?? Data("[]".utf8)
    }

    // decode reads a list from JSON one design at a time, so one design this
    // version cannot read does not lose the rest. Each is refitted to its
    // template.
    static func decode(_ data: Data) -> [SavedDesign] {
        guard let items = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        let dec = JSONDecoder()
        var out: [SavedDesign] = []
        for item in items {
            // A bare number or string is no design, and serializing one
            // raises rather than throws, so it is skipped before.
            guard JSONSerialization.isValidJSONObject(item),
                  let one = try? JSONSerialization.data(withJSONObject: item),
                  var d = try? dec.decode(SavedDesign.self, from: one),
                  !d.isPreset, !out.contains(where: { $0.id == d.id }) else { continue }
            d.design = d.design.fitted
            out.append(d)
        }
        return Array(out.prefix(limit))
    }

    // find looks a design up by id among the presets and the saved ones.
    static func find(_ id: String) -> SavedDesign? {
        DesignPresets.all.first { $0.id == id } ?? saved().first { $0.id == id }
    }

    // all are the designs a family's complication can pick: the person's
    // own first, then the presets.
    static func all(for family: DesignFamily) -> [SavedDesign] {
        saved().filter { $0.design.template.family == family } + DesignPresets.presets(for: family)
    }

    // newName suggests a name not yet used, e.g. "Double ring 2".
    static func newName(_ template: DesignTemplate, among list: [SavedDesign]) -> String {
        let names = Set(list.map(\.name))
        if !names.contains(template.title) { return template.title }
        var n = 2
        while names.contains("\(template.title) \(n)") { n += 1 }
        return "\(template.title) \(n)"
    }
}

// DesignText writes the short texts a design shows beside its gauges.
enum DesignText {
    // brief is a metric as a few words for a line of text, e.g. "Rain 40%".
    static func brief(_ r: MetricReading) -> String {
        switch r.metric {
        case .temperature, .condition, .rainNextHour, .moon, .bonxie: r.metric == .temperature ? r.value : r.inline
        case .feelsLike: "Feels \(r.value)"
        case .highLow: r.inline
        case .rainChance: "\(r.precip ?? "Rain") \(r.value)"
        case .uv: "UV \(r.value)"
        case .wind: r.value + (r.windFrom.map { " " + compass($0) } ?? "")
        case .gusts: "Gusts \(r.value)"
        case .humidity: "Humid \(r.value)"
        case .dewPoint: "Dew \(r.value)"
        case .pressure: r.value
        case .visibility: "Vis \(r.value)"
        case .cloudCover: "Cloud \(r.value)"
        case .sun: "\(r.label) \(r.value)"
        case .bestHour: r.inline
        case .airQuality: "AQI \(r.short)"
        }
    }

    // caption is the small label under a value: its unit when it has one,
    // else its name.
    static func caption(_ r: MetricReading) -> String {
        r.unit ?? (r.metric == .rainChance ? r.precip ?? "Rain" : r.label)
    }

    // scaleNote says in a sentence where a gauge's value sits on its scale,
    // for the builder.
    static func scaleNote(_ g: GaugeReading) -> String {
        let value = [g.value, g.unit].compactMap { $0 }.joined(separator: " ")
        switch g.metric {
        case .rainNextHour:
            return "Now \(value). Fills as rain or snow nears within the hour, and drains as it runs out."
        case .sun:
            return "Next is \(g.tag.lowercased()) at \(g.value). Runs from sunrise to sunset by day, and sunset to sunrise at night."
        case .moon:
            return "Now \(value) lit."
        case .temperature where (g.fraction ?? 0) > 0 && (g.fraction ?? 1) < 1,
             .feelsLike where (g.fraction ?? 0) > 0 && (g.fraction ?? 1) < 1:
            return "Now \(value), between today's low of \(g.low) and high of \(g.high)."
        default:
            guard g.fraction != nil else { return "Now \(value). The forecast has no scale for it yet." }
            return "Now \(value), on a scale from \(g.low) to \(g.high)."
        }
    }

    // line joins the brief texts of the metrics the forecast has.
    static func line(_ metrics: [WeatherMetric], _ fc: Forecast, at date: Date,
                     imperial: Bool = imperialUnits()) -> String? {
        let parts = metrics.compactMap { MetricReader.read($0, fc, at: date, imperial: imperial).map(brief) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // spoken describes a design's readings for VoiceOver.
    static func spoken(_ design: Design, _ fc: Forecast, at date: Date,
                       imperial: Bool = imperialUnits()) -> String {
        var seen: [WeatherMetric] = []
        for m in design.fitted.slots where !seen.contains(m) { seen.append(m) }
        return spokenUnits(
            seen.compactMap { MetricReader.read($0, fc, at: date, imperial: imperial)?.inline }.joined(separator: ", "))
    }
}

extension Design {
    // moments are the stretches the design rises in the Smart Stack for: rain
    // near for a design that shows rain, high UV for one that shows UV, and
    // the hour before sunset for one that shows the sun.
    func moments(_ fc: Forecast, now: Date) -> [DateInterval] {
        var out: [DateInterval] = []
        if slots.contains(.rainNextHour) || slots.contains(.rainChance), let w = WatchMoments.rainSoon(fc, now: now) {
            out.append(w)
        }
        if slots.contains(.uv), let w = WatchMoments.uvHigh(fc, now: now) { out.append(w) }
        if slots.contains(.sun), let w = WatchMoments.sunsetSoon(fc, now: now) { out.append(w) }
        return out
    }
}
