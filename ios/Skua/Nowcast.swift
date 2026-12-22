import Foundation

// NowcastPoint is one minute of the next hour's precipitation, read from the
// minute series when the source has one and from the 15-minute series otherwise.
struct NowcastPoint: Identifiable {
    // time is the start of the minute.
    let time: Date
    // mmPerHour is the precipitation intensity in millimeters per hour.
    let mmPerHour: Double
    // chance is the probability that precipitation falls in the minute, as a
    // 0 to 1 fraction, zero for a point spread from the 15-minute series.
    let chance: Double
    var id: Date { time }
}

// RainOutlook is what the next hour's nowcast says about precipitation.
enum RainOutlook: Equatable {
    // unknown means the forecast carries no nowcast for the coming hour.
    case unknown
    // dry means nothing falls through the end of the nowcast.
    case dry(through: Date)
    // starts means precipitation begins at a moment, after a dry spell, and
    // stops at a later moment when the nowcast shows it ending.
    case starts(at: Date, stops: Date?)
    // falling means precipitation is falling now and stops at a moment when
    // the nowcast shows it ending.
    case falling(stops: Date?)
}

// Nowcast reads the next hour of precipitation the same way on the watch, in
// its complications, and in the phone's rain alert.
enum Nowcast {
    // wetMMPerHour is the intensity at or above which a minute counts as rain,
    // the same line the phone's rain call draws, so a trace below it reads as
    // radar noise on every surface.
    static let wetMMPerHour = 0.5

    // likelyChance is the chance a wet minute needs to count toward a coming
    // rain: a minute counts only when rain is more likely than not, read as a
    // chance of one half or more.
    static let likelyChance = 0.5

    // traceMMPerHour is the intensity below which nothing measurable falls,
    // where a rain that has started counts as stopped.
    static let traceMMPerHour = 0.05

    // wetWords are condition fragments that mean precipitation is falling now,
    // matching the phone's rain call.
    private static let wetWords = ["rain", "shower", "drizzle", "storm", "thunder", "snow", "sleet"]

    // freshFor is how long the current observation speaks for the present.
    private static let freshFor: TimeInterval = 30 * 60

    // span is how far ahead the nowcast reaches.
    static let span: TimeInterval = 3600

    // bucket is the width of one point in the 15-minute series.
    private static let bucket: TimeInterval = 15 * 60

    // series returns the minute-by-minute intensity and chance from now to the
    // end of the nowcast, at most an hour. A 15-minute point is spread evenly
    // over its minutes, since that is all the coarser series knows. That series
    // is model output with no chance, so its minutes carry a chance of zero:
    // they draw the chart but never start a rain.
    static func series(_ fc: Forecast, now: Date = Date()) -> [NowcastPoint] {
        let end = now.addingTimeInterval(span)
        if let minutes = fc.minutes, !minutes.isEmpty {
            return minutes
                .filter { $0.time.addingTimeInterval(60) > now && $0.time < end }
                .map { NowcastPoint(time: $0.time, mmPerHour: $0.mmPerHour, chance: $0.chance) }
        }
        var points: [NowcastPoint] = []
        for p in fc.minutely ?? [] {
            let rate = p.precipMM * 3600 / bucket
            for m in 0..<Int(bucket / 60) {
                let t = p.time.addingTimeInterval(Double(m) * 60)
                if t.addingTimeInterval(60) > now && t < end {
                    points.append(NowcastPoint(time: t, mmPerHour: rate, chance: 0))
                }
            }
        }
        return points
    }

    // outlook reads the series: whether it is falling now, starts later, or
    // stays dry, with the start and stop moments the data shows. Falling now
    // follows the phone's rain call: a wet condition or a rain rate in a fresh
    // observation, else a first minute that is both wet and likely. Rain
    // starts at the first minute that is both wet and likely. Only Apple's
    // minute nowcast can say dry or starting: the model's 15-minute series
    // reads as unknown.
    static func outlook(_ fc: Forecast, now: Date = Date()) -> RainOutlook {
        let points = series(fc, now: now)
        let stopped: (NowcastPoint) -> Bool = { $0.mmPerHour < traceMMPerHour }
        if wetNow(fc, points: points, now: now) {
            return .falling(stops: points.first(where: stopped).map { max($0.time, now) })
        }
        guard fc.minutes?.isEmpty == false, let last = points.last else { return .unknown }
        if let startIdx = points.firstIndex(where: likelyWet) {
            let start = points[startIdx]
            let stop = points[startIdx...].first(where: stopped)?.time
            return .starts(at: max(start.time, now), stops: stop)
        }
        return .dry(through: last.time.addingTimeInterval(60))
    }

    // likelyWet reports whether a minute counts as rain: wet enough to count and
    // more likely than not.
    private static func likelyWet(_ p: NowcastPoint) -> Bool {
        p.mmPerHour >= wetMMPerHour && p.chance >= likelyChance
    }

    // isWet reports whether a condition names precipitation falling now.
    static func isWet(_ condition: String) -> Bool {
        let cond = condition.lowercased()
        return wetWords.contains(where: cond.contains)
    }

    // wetNow reports whether precipitation is falling at the moment.
    private static func wetNow(_ fc: Forecast, points: [NowcastPoint], now: Date) -> Bool {
        let c = fc.current
        if now.timeIntervalSince(c.time) < freshFor {
            if c.precipMM >= wetMMPerHour || isWet(c.condition) { return true }
        }
        return points.first.map(likelyWet) ?? false
    }

    // hasPrecip reports whether rain falls or starts in the next hour, which
    // is when the minute chart earns its place.
    static func hasPrecip(_ fc: Forecast, now: Date = Date()) -> Bool {
        switch outlook(fc, now: now) {
        case .starts, .falling: return !series(fc, now: now).isEmpty
        case .dry, .unknown: return false
        }
    }

    // word names what falls, from the minute series' type when it has one and
    // the coming hour's condition otherwise, e.g. "Rain" or "Snow".
    static func word(_ fc: Forecast, now: Date = Date()) -> String {
        if let kind = fc.minutes?.first(where: { $0.time >= now.addingTimeInterval(-60) && $0.kind != "none" })?.kind {
            switch kind {
            case "snow": return "Snow"
            case "sleet": return "Sleet"
            case "hail": return "Hail"
            case "mixed": return "Mixed rain and snow"
            default: return "Rain"
            }
        }
        let cond = (fc.hourly.first(where: { $0.time.addingTimeInterval(3600) > now })?.condition ?? fc.current.condition)
            .lowercased()
        if cond.contains("snow") || cond.contains("flurr") { return "Snow" }
        if cond.contains("sleet") { return "Sleet" }
        return "Rain"
    }

    // tag is what falls in one word for a label, e.g. "Rain" or "Snow".
    // Mixed rain and snow reads as rain, since rain is part of it.
    static func tag(_ fc: Forecast, now: Date = Date()) -> String {
        let w = word(fc, now: now)
        return ["Snow", "Sleet", "Hail"].contains(w) ? w : "Rain"
    }

    // ongoing is a tag as falling now, e.g. "Raining" or "Snowing".
    static func ongoing(_ tag: String) -> String { tag + "ing" }

    // reach is where the nowcast's data ends, nil when there is none.
    static func reach(_ fc: Forecast, now: Date = Date()) -> Date? {
        series(fc, now: now).last?.time.addingTimeInterval(60)
    }

    // minutesUntil is the whole minutes from now to a moment, at least zero.
    static func minutesUntil(_ date: Date, now: Date = Date()) -> Int {
        max(0, Int((date.timeIntervalSince(now) / 60).rounded()))
    }

    // short is the outlook in a few words for a complication, like "Rain in 12
    // min" or "Dry for the next hour", nil when there is no nowcast.
    static func short(_ fc: Forecast, now: Date = Date()) -> String? {
        let what = word(fc, now: now)
        switch outlook(fc, now: now) {
        case .unknown:
            return nil
        case .dry(let through):
            let mins = minutesUntil(through, now: now)
            return mins >= 55 ? "Dry for the next hour" : "Dry next \(mins) min"
        case .starts(let at, _):
            let mins = minutesUntil(at, now: now)
            return mins <= 1 ? "\(what) starting" : "\(what) in \(mins) min"
        case .falling(let stops):
            guard let stops else {
                guard let end = reach(fc, now: now) else { return "\(what) now" }
                let mins = minutesUntil(end, now: now)
                return mins >= 55 ? "\(what) all hour" : "\(what) next \(mins) min"
            }
            let mins = minutesUntil(stops, now: now)
            return mins <= 1 ? "\(what) stopping" : "\(what) stops in \(mins) min"
        }
    }

    // compact is the outlook in a few characters for a corner's curved label
    // or a narrow inline slot, e.g. "Rain in 12m" or "Stops in 25m", nil
    // when there is no nowcast. A corner drops what falls from the stop,
    // where the symbol beside it already says it.
    static func compact(_ fc: Forecast, now: Date = Date(), corner: Bool = false) -> String? {
        let what = tag(fc, now: now)
        switch outlook(fc, now: now) {
        case .unknown:
            return nil
        case .dry(let through):
            let mins = minutesUntil(through, now: now)
            return mins >= 55 ? "Dry next hour" : "Dry next \(mins)m"
        case .starts(let at, _):
            let mins = minutesUntil(at, now: now)
            return mins <= 1 ? "\(what) starting" : "\(what) in \(mins)m"
        case .falling(let stops):
            guard let stops else {
                guard let end = reach(fc, now: now) else { return "\(what) now" }
                let mins = minutesUntil(end, now: now)
                return mins >= 55 ? "\(what) all hour" : "\(what) next \(mins)m"
            }
            let mins = minutesUntil(stops, now: now)
            if mins <= 1 { return corner ? "Stopping" : "\(what) stopping" }
            return corner ? "Stops in \(mins)m" : "\(what) stops in \(mins)m"
        }
    }

    // sentence is the outlook as a full sentence for the watch's now screen,
    // with clock times in the place's zone, nil when there is no nowcast.
    static func sentence(_ fc: Forecast, now: Date = Date()) -> String? {
        let what = word(fc, now: now)
        switch outlook(fc, now: now) {
        case .unknown:
            return nil
        case .dry:
            return short(fc, now: now).map { $0 + "." }
        case .starts(let at, let stops):
            let mins = minutesUntil(at, now: now)
            let lead = mins <= 1 ? "\(what) starting now" : "\(what) starting around \(at.placeTime), in \(mins) min"
            guard let stops else {
                return lead + (reach(fc, now: now).map { ", and still falling at \($0.placeTime)." } ?? ".")
            }
            return lead + ", stopping about \(minutesUntil(stops, now: at)) min later."
        case .falling(let stops):
            guard let stops else {
                guard let end = reach(fc, now: now) else { return "\(what) falling now." }
                guard minutesUntil(end, now: now) < 55 else { return "\(what) for the next hour." }
                return "\(what) through \(end.placeTime), as far as the nowcast reaches."
            }
            return "\(what) stopping around \(stops.placeTime), in \(minutesUntil(stops, now: now)) min."
        }
    }

    // wetWindow is the stretch of the next hour that is wet, used to tell the
    // Smart Stack when the rain widget matters, nil when the hour is dry.
    static func wetWindow(_ fc: Forecast, now: Date = Date()) -> DateInterval? {
        switch outlook(fc, now: now) {
        case .starts(let at, let stops):
            return DateInterval(start: at, end: max(at.addingTimeInterval(60), stops ?? now.addingTimeInterval(span)))
        case .falling(let stops):
            return DateInterval(start: now, end: max(now.addingTimeInterval(60), stops ?? now.addingTimeInterval(span)))
        case .dry, .unknown:
            return nil
        }
    }
}
