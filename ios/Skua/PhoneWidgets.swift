import Foundation

// PhoneDesignShape is one of the phone's design widgets, named for what it
// draws: rings for the round Lock Screen slot and the Home Screen squares,
// gauges for the wide Lock Screen slot and the Home Screen's medium, and a
// line of text beside the Lock Screen clock.
enum PhoneDesignShape: String, CaseIterable, Sendable {
    case rings, gauges, line

    // kind is the widget kind.
    var kind: String {
        switch self {
        case .rings: "SkuaPhoneRings"
        case .gauges: "SkuaPhoneGauges"
        case .line: "SkuaPhoneLine"
        }
    }

    // families are the design families the shape draws. A corner gauge is
    // a single gauge, which a ring draws as well.
    var families: [DesignFamily] {
        switch self {
        case .rings: [.circular, .corner]
        case .gauges: [.rectangular]
        case .line: [.inline]
        }
    }

    // fallbackID is the ready-made design a new widget starts on, and the
    // one it returns to when its design is deleted.
    var fallbackID: String {
        switch self {
        case .rings: "preset.c.rain-humidity-uv"
        case .gauges: "preset.r.temp-wind-rain"
        case .line: "preset.i.temp-wind"
        }
    }
}

// PhoneDesigns holds the rules for the designs on the phone's widgets: which
// designs a widget lists, which one it draws, and how a corner gauge becomes
// a ring.
enum PhoneDesigns {
    // needsExtras reports whether a design shows air quality, which a widget
    // fetches beside the forecast.
    static func needsExtras(_ d: Design) -> Bool {
        legend(d).contains { $0 == .airQuality }
    }

    // own are the person's designs a shape lists, oldest first.
    static func own(_ shape: PhoneDesignShape, saved: [SavedDesign]) -> [SavedDesign] {
        saved.filter { shape.families.contains($0.design.template.family) }
    }

    // ready are the ready-made designs a shape lists, in picker order.
    static func ready(_ shape: PhoneDesignShape) -> [SavedDesign] {
        DesignPresets.all.filter { shape.families.contains($0.design.template.family) }
    }

    // resolve picks the design a widget draws: the one picked while it
    // still exists and suits the shape, else the shape's fallback.
    static func resolve(_ id: String?, shape: PhoneDesignShape, saved: [SavedDesign]) -> SavedDesign {
        let known = (saved + DesignPresets.all).first { $0.id == id }
        if let known, shape.families.contains(known.design.template.family) { return known }
        return DesignPresets.all.first { $0.id == shape.fallbackID } ?? DesignPresets.all[0]
    }

    // drawn is the design as the shape draws it. A corner gauge becomes a
    // ring around its own value.
    static func drawn(_ d: Design) -> Design {
        let fitted = d.fitted
        guard fitted.template == .cornerGauge else { return fitted }
        return Design(.ring, [fitted.metric(0), fitted.metric(0)])
    }

    // legend are a design's metrics once each, in slot order, which the
    // Home Screen lists beside the drawing.
    static func legend(_ d: Design) -> [WeatherMetric] {
        var seen: [WeatherMetric] = []
        for m in d.fitted.slots where !seen.contains(m) { seen.append(m) }
        return seen
    }
}

// PhoneTimeline sets the entries of a phone widget's timeline: one now, one
// every five minutes through the hour for a design that counts down to
// rain, and one at each hour for six hours, each read from the forecast at
// its own time. It asks for a new forecast in half an hour, or a quarter
// hour while rain is near.
enum PhoneTimeline {
    // dates are the entry times.
    static func dates(now: Date, fiveMinute: Bool) -> [Date] {
        var out = [now]
        if fiveMinute { out += (1...12).map { now.addingTimeInterval(Double($0) * 300) } }
        let hourStart = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
        out += (1...6).map { hourStart.addingTimeInterval(Double($0) * 3600) }
        return Array(Set(out)).filter { $0 >= now }.sorted()
    }

    // reload is when to ask for a new forecast.
    static func reload(_ fc: Forecast?, now: Date) -> Date {
        let wet = fc.flatMap { Nowcast.wetWindow($0, now: now) } != nil
        return now.addingTimeInterval(wet ? 15 * 60 : 30 * 60)
    }
}
