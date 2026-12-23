import SwiftUI

// showerChance is the rain chance at and above which an hour or a window reads
// as maybe wet instead of clear, short of the rain hazard.
let showerChance = 30

// HourKind is the sort of falling weather that changes a plan.
enum HourKind: String {
    case storm, ice, heavySnow, downpour, sleet, snow, flurries

    // init reads a condition from either weather source, and the hour's melted
    // water in millimeters where that changes the kind. It is nil for plain rain
    // and for dry weather.
    init?(condition: String, precipMM: Double) {
        let c = condition.lowercased()
        func has(_ words: String...) -> Bool { words.contains { c.contains($0) } }
        if has("storm", "hurricane") {
            self = .storm
        } else if has("freezing") {
            self = .ice
        } else if has("sleet", "wintry", "hail") {
            self = .sleet
        } else if has("snow", "flurries", "blizzard") {
            // A millimeter of water is about a centimeter of snow.
            self = has("heavy", "blizzard") || precipMM >= 1 ? .heavySnow : has("flurries") ? .flurries : .snow
        } else if has("heavy rain") || precipMM >= 2.5 {
            self = .downpour
        } else {
            return nil
        }
    }

    // word names the kind beside a chance, e.g. "40% thunder".
    var word: String {
        switch self {
        case .storm: "thunder"
        case .ice: "ice"
        case .heavySnow, .snow, .flurries: "snow"
        case .sleet: "sleet"
        case .downpour: "rain"
        }
    }

    // isFrozen reports snow, sleet, or ice, which rain words never fit.
    var isFrozen: Bool { self != .storm && self != .downpour }
}

// Falling is what comes down in a wet hour, plain rain included, worst first in the
// order the grades rank it. It holds the words the headline and the stops use.
enum Falling: Int {
    case storm, ice, heavySnow, downpour, rain, sleet, snow, flurries

    // init names an hour already known to be wet, plain rain when nothing else fits.
    init(condition: String, precipMM: Double) {
        self.init(HourKind(condition: condition, precipMM: precipMM))
    }

    // init names the falling weather for a kind, plain rain for none.
    init(_ kind: HourKind?) {
        switch kind {
        case .storm: self = .storm
        case .ice: self = .ice
        case .heavySnow: self = .heavySnow
        case .downpour: self = .downpour
        case .sleet: self = .sleet
        case .snow: self = .snow
        case .flurries: self = .flurries
        case nil: self = .rain
        }
    }

    // isFrozen reports weather that ends rather than clears, since it stays on the
    // ground after the sky quits.
    var isFrozen: Bool {
        switch self {
        case .storm, .downpour, .rain: false
        case .ice, .heavySnow, .sleet, .snow, .flurries: true
        }
    }

    // name is the weather in the middle of a headline.
    var name: String {
        switch self {
        case .storm: "thunderstorms"
        case .ice: "freezing rain"
        case .heavySnow: "heavy snow"
        case .downpour: "heavy rain"
        case .rain: "rain"
        case .sleet: "sleet"
        case .snow: "snow"
        case .flurries: "a few flakes"
        }
    }

    // now opens a headline while it is falling.
    var now: String {
        switch self {
        case .storm: "It's storming now"
        case .ice: "Freezing rain now"
        case .heavySnow: "It's snowing hard now"
        case .downpour: "It's pouring now"
        case .rain: "It's raining now"
        case .sleet: "It's sleeting now"
        case .snow: "It's snowing now"
        case .flurries: "Flurries now"
        }
    }

    // starts is the title of the stop where it begins.
    var starts: String {
        switch self {
        case .storm: "Storms likely"
        case .ice: "Freezing rain likely"
        case .heavySnow: "Heavy snow likely"
        case .downpour: "Heavy rain likely"
        case .rain: "Rain likely"
        case .sleet: "Sleet likely"
        case .snow, .flurries: "Snow likely"
        }
    }

    // ends is the title of the stop where it is over.
    var ends: String {
        switch self {
        case .storm: "Storms clear"
        case .ice: "Freezing rain ends"
        case .downpour, .rain: "Rain clears"
        case .sleet: "Sleet ends"
        case .heavySnow, .snow, .flurries: "Snow ends"
        }
    }

    // label names it on the tile of the stop where it begins.
    var label: String {
        switch self {
        case .storm: "Storms"
        case .ice: "Ice"
        case .heavySnow: "Heavy snow"
        case .downpour: "Heavy rain"
        case .rain: "Rain"
        case .sleet: "Sleet"
        case .snow, .flurries: "Snow"
        }
    }

    // roughChance is the chance at and above which it grades Rough.
    var roughChance: Int {
        switch self {
        case .storm, .ice, .heavySnow: 50
        case .downpour, .rain, .sleet, .snow, .flurries: 60
        }
    }

    // hint is a tile's small line, surer when the chance is rough.
    func hint(rough: Bool) -> String {
        switch self {
        case .storm: rough ? "thunderstorms" : "thunder possible"
        case .ice: rough ? "icy, take care" : "could turn icy"
        case .heavySnow: rough ? "heavy snow" : "could snow hard"
        case .downpour: rough ? "heavy rain" : "could pour"
        case .rain: "jacket weather"
        case .sleet: rough ? "sleet" : "could sleet"
        case .snow: "snow likely"
        case .flurries: "a few flakes"
        }
    }

    // stays is the headline while it is falling with no end in sight, at an hour of
    // the place's day.
    func stays(hour: Int) -> String {
        switch self {
        case .storm: return "\(now). Stay in until it passes."
        case .ice: return "\(now). Stay off the road if you can."
        case .heavySnow: return "\(now). Give any trip twice the time."
        case .sleet, .snow: return "\(now)."
        case .flurries: return "\(now). Stick out your tongue and carry on."
        case .downpour, .rain:
            let part: String
            switch hour {
            case 5..<12: part = "morning"
            case 12..<17: part = "afternoon"
            case 17..<21: part = "evening"
            default: return "\(now) and it's staying. Keep a proper jacket by the door."
            }
            return "\(now), and the \(part) stays wet. A good day for a proper jacket."
        }
    }

    // icon marks the starting stop.
    var icon: String {
        switch self {
        case .storm: "cloud.bolt.rain.fill"
        case .downpour, .rain: "umbrella.fill"
        case .ice, .heavySnow, .sleet, .snow, .flurries: "cloud.snow.fill"
        }
    }

    // advice is what she says when it may come but is not a sure thing.
    var advice: String {
        switch self {
        case .storm: "Thunderstorms could roll through. Keep a roof in reach, and go in at the first rumble."
        case .ice:
            "Rain could freeze where it lands. Check the road before you go, and walk like me, slow and flat-footed."
        case .heavySnow: "It could miss you, or it could really snow. Put your boots by the door."
        case .downpour: "It might miss you. If it doesn't, it'll pour, so keep the real rain gear handy."
        case .rain: "Rain is on its way. Bring a jacket."
        case .sleet: "Sleet could rattle through. Hood up, and watch for slick steps."
        case .snow: "Snow's likely. Boots, a warm coat, and a few extra minutes on the road."
        case .flurries: "A few flakes could drift by. Stick out your tongue and carry on."
        }
    }
}

// Hazard is the falling weather that decides whether to be outside at all, in the
// order the grades rank it.
enum Hazard: Int, CaseIterable {
    case storm, ice, heavySnow, downpour

    // init names the hazard of a kind of falling weather, nil for the kinds a coat
    // can handle.
    init?(_ kind: HourKind?) {
        switch kind {
        case .storm: self = .storm
        case .ice: self = .ice
        case .heavySnow: self = .heavySnow
        case .downpour: self = .downpour
        case .sleet, .snow, .flurries, nil: return nil
        }
    }

    // falling is the hazard as falling weather.
    var falling: Falling {
        switch self {
        case .storm: .storm
        case .ice: .ice
        case .heavySnow: .heavySnow
        case .downpour: .downpour
        }
    }

    // name is the hazard beside a chance or in a sentence.
    var name: String {
        switch self {
        case .storm: "thunder"
        case .ice: "ice"
        case .heavySnow: "heavy snow"
        case .downpour: "heavy rain"
        }
    }

    // likely is the small line when there is no hour to go out in.
    var likely: String { self == .storm ? "storms likely" : "\(name) likely" }

    // are opens the sentence that says to stay in.
    var are: String {
        switch self {
        case .storm: "Storms are"
        case .ice: "Ice is"
        case .heavySnow: "Heavy snow is"
        case .downpour: "Heavy rain is"
        }
    }

    // care is what to do about it for someone who has to go out.
    var care: String {
        switch self {
        case .storm: "Keep a roof in reach."
        case .ice: "Check the road first."
        case .heavySnow: "Give it twice the time."
        case .downpour: "Take the real rain gear."
        }
    }
}

// Trouble is what to say of the daylight left when every hour of it has a hazard.
enum Trouble: Equatable {
    // risky is the hour least likely to go wrong, when one is short of Rough.
    case risky(Hazard, chance: Int, at: Date)
    // stayIn is the hazard that covers the most hours, when all of them are Rough.
    case stayIn(Hazard)

    // hazard is the weather behind it.
    var hazard: Hazard {
        switch self {
        case .risky(let hazard, _, _), .stayIn(let hazard): hazard
        }
    }

    // chance is the least risky hour's chance, 0 when staying in.
    var chance: Int { if case .risky(_, let chance, _) = self { chance } else { 0 } }

    // staysIn reports that there is no hour to name.
    var staysIn: Bool { if case .stayIn = self { true } else { false } }

    // label is the tile's label.
    var label: String { staysIn ? "Outside" : "Least risky" }

    // title is the stop's title in a list.
    var title: String { staysIn ? "Stay in" : "Least risky" }

    // detail is the small line.
    var detail: String {
        switch self {
        case .risky(let hazard, let chance, _): "\(chance)% \(hazard.name)"
        case .stayIn(let hazard): hazard.likely
        }
    }

    // line is the longer sentence, for the headline and the sheets.
    var line: String {
        switch self {
        case .risky(let hazard, let chance, let at):
            "If you have to go out, \(at.placeHour) has the lowest chance of \(hazard.name), \(chance)%. \(hazard.care)"
        case .stayIn(let hazard):
            "No good hour outside today. \(hazard.are) likely right up to dark, so stay in if you can."
        }
    }

    // tint matches the grade of the hours behind it.
    var tint: Color { staysIn ? Theme.warn : Theme.amber }
}

// The grades, the shift search, and the best hour all read an hour's trouble
// through these, so a storm never counts in one place and not another.
extension HourlyPoint {
    // kind is the falling weather likely enough to plan around, nil under a 30%
    // chance and for plain rain.
    var kind: HourKind? {
        precipProb >= showerChance ? HourKind(condition: condition, precipMM: precipMM) : nil
    }

    // isTrouble reports an hour never worth calling the best one.
    var isTrouble: Bool {
        switch kind {
        case .storm, .ice, .heavySnow, .downpour, .sleet: true
        case .snow, .flurries, nil: false
        }
    }

    // hazard is the weather that makes the hour one to stay in for, nil for none.
    var hazard: Hazard? { Hazard(kind) }

    // wetPick is the chance to show on a pick likely enough to be wet that it earns no
    // praise, e.g. "70% rain", nil for a dry one.
    var wetPick: String? {
        guard kind != .flurries, precipProb >= (kind == .sleet ? showerChance : 50) else { return nil }
        return "\(precipProb)% \(falls)"
    }

    // isGood reports an hour that grades Good on its own.
    var isGood: Bool {
        if let kind {
            let fair: Int
            switch kind {
            case .snow: fair = 50
            case .flurries: fair = 101
            default: fair = 30
            }
            if precipProb >= fair { return false }
        }
        if !(kind?.isFrozen ?? false), precipProb >= 50 { return false }
        return (apparentTempC ?? tempC) < 36 && (windGustKph ?? 0) < 50 && tempC > 0
    }

    // isOver reports whether the hour ends by a moment, such as sunset.
    func isOver(by end: Date) -> Bool { time.addingTimeInterval(3600) <= end }

    // falling is what the hour would bring if it is wet.
    var falling: Falling { Falling(condition: condition, precipMM: precipMM) }

    // falls names what the hour's chance is of: rain, thunder, snow, sleet, or ice.
    var falls: String { HourKind(condition: condition, precipMM: precipMM)?.word ?? "rain" }

    // isFoggy reports fog, but not haze or smoke.
    var isFoggy: Bool { condition.localizedCaseInsensitiveContains("fog") }
}

// Waypoint is one stop on the day's flight plan: when it lands, what it is, and
// why it matters. The dashboard card and the home-screen widget both render it.
struct Waypoint: Identifiable {
    // at is when the stop happens and orders the timeline.
    let at: Date
    // isNow pins the stop to the present, drawing "Now" instead of a clock time.
    let isNow: Bool
    // icon marks the stop.
    let icon: String
    // tint colors the stop.
    let tint: Color
    // title tells the stop.
    let title: String
    // detail is an optional second line with the bird's read or a number.
    let detail: String?
    // starts is the weather this stop begins, nil for any other stop.
    var starts: Falling?
    // rough reports a starting stop whose chance grades Rough.
    var rough = false
    // ends is the weather this stop is the end of, nil for any other stop.
    var ends: Falling?
    // peak is the day's top temperature in Celsius, nil for any other stop.
    var peak: Double?
    // trouble is set on the pick when every hour left has a hazard.
    var trouble: Trouble?
    // namesHour reports a stop with a time to show, which staying in has not.
    var namesHour: Bool { !(trouble?.staysIn ?? false) }
    // headline is the stop in one line, for a list with no room for its detail.
    var headline: String { namesHour ? title : "\(title), \(trouble?.detail ?? "")" }
    var id: String { title + "\(at.timeIntervalSince1970)" }
}

// FlightPlan reads the day as a plan, not a forecast: when to be out, what to
// avoid, and the moments that actually change a decision. The dashboard card and
// the widget share it so both fly the day the same way.
enum FlightPlan {
    // stops composes the full itinerary for the widget timeline. keyMoments picks
    // the useful few for the card. The window (when to be out) always appears.
    static func stops(for forecast: Forecast, lightning: Lightning? = nil) -> [Waypoint] {
        var stops: [Waypoint] = []
        let now = Date()
        let c = forecast.current
        stops.append(
            Waypoint(
                at: now, isNow: true, icon: conditionSymbol(c.condition, night: !c.isDay),
                tint: tempColor(c.tempC), title: "\(f(c.tempC))° and \(c.condition.lowercased())",
                detail: "Feels \(f(c.apparentTempC))°"))

        let coming = forecast.hourly.filter { $0.time > now && $0.time < now.addingTimeInterval(18 * 3600) }

        // The single most useful stop: when to actually be outside, always shown.
        if let window = bestWindow(forecast, now: now) {
            stops.append(window)
        }

        // The next change in sky category.
        if let change = coming.first(where: {
            skyFamily($0.condition) != skyFamily(c.condition) && $0.falling != .flurries
        }) {
            stops.append(
                Waypoint(
                    at: change.time, isNow: false, icon: conditionSymbol(change.condition, night: isNight(change.time, daily: forecast.daily)),
                    tint: Theme.slate, title: "\(change.condition) moves in", detail: nil))
        }

        // The wet window opening, and where it is over. A few flakes are no stop.
        if let wetIdx = coming.firstIndex(where: { $0.precipProb >= 40 && $0.falling != .flurries }) {
            let wet = coming[wetIdx]
            stops.append(
                Waypoint(
                    at: wet.time, isNow: false, icon: wet.falling.icon, tint: Theme.rain,
                    title: wet.falling.starts, detail: "\(wet.precipProb)% chance", starts: wet.falling,
                    rough: wet.precipProb >= wet.falling.roughChance))
            let spell = spell(coming[wetIdx...])
            if let clear = coming[spell.endIndex...].first {
                let last = spell.last { $0.falling != .flurries }?.falling ?? wet.falling
                stops.append(
                    Waypoint(
                        at: clear.time, isNow: false, icon: last.isFrozen ? "cloud.fill" : "sun.max.fill",
                        tint: last.isFrozen ? Theme.slate : Theme.yellow, title: last.ends,
                        detail: last.isFrozen ? nil : "skies open back up", ends: last))
            }
        }

        // Peak heat still ahead, framed as a hazard with how fast the sun burns.
        if let peak = coming.max(by: { feels($0) < feels($1) }), feels(peak) > feels(c) + 1 {
            var detail = "\(f(peak.tempC))° feels like \(f(feels(peak)))°"
            if let uv = peak.uvIndex, uv >= 4 {
                detail = "feels \(f(feels(peak)))°, UV \(Int(uv.rounded())), burn ~\(uvBurnMinutes(uv))m"
            }
            stops.append(
                Waypoint(
                    at: peak.time, isNow: false, icon: "thermometer.sun.fill",
                    tint: tempColor(peak.tempC),
                    title: "\(isHot(peak.tempC) ? "Peak heat" : "Warmest"), \(f(peak.tempC))°", detail: detail,
                    peak: peak.tempC))

            // On a hot day, when it finally eases back to something bearable.
            if feels(peak) >= 30,
                let ease = coming.first(where: { $0.time > peak.time && $0.tempC <= peak.tempC - 5 }) {
                stops.append(
                    Waypoint(
                        at: ease.time, isNow: false, icon: "thermometer.medium", tint: Theme.rain,
                        title: "Heat eases", detail: "back to \(f(ease.tempC))°"))
            }
        }

        // The next sun event, plus the golden hour just before a sunset.
        if let today = forecast.daily.first {
            if today.sunrise > now {
                stops.append(
                    Waypoint(
                        at: today.sunrise, isNow: false, icon: "sunrise.fill", tint: Theme.yellow,
                        title: "Sunrise", detail: nil))
            } else if today.sunset > now {
                let golden = today.sunset.addingTimeInterval(-40 * 60)
                if golden > now {
                    stops.append(
                        Waypoint(
                            at: golden, isNow: false, icon: "camera.fill", tint: Theme.amber,
                            title: "Golden hour", detail: "warm light, long shadows"))
                }
                stops.append(
                    Waypoint(
                        at: today.sunset, isNow: false, icon: "sunset.fill", tint: Theme.amber,
                        title: "Sunset", detail: nil))
            }
        }

        // A storm rolling in, when lightning risk is on the board.
        if let l = lightning, l.hasNext, l.next > now, l.next < now.addingTimeInterval(18 * 3600) {
            stops.append(
                Waypoint(
                    at: l.next, isNow: false, icon: "cloud.bolt.fill", tint: lightningColor(l.level),
                    title: l.imminent ? "Storms closing in" : "Storm risk builds",
                    detail: l.stormHours > 0 ? "\(l.stormHours)h of storms" : nil))
        }

        // Wind picking up, when a gust jumps well above the current breeze.
        if let windy = coming.first(where: {
            let g = $0.windGustKph ?? $0.windKph
            return g >= 40 && g >= c.windGustKph + 16
        }) {
            let g = windy.windGustKph ?? windy.windKph
            stops.append(
                Waypoint(
                    at: windy.time, isNow: false, icon: "wind", tint: Theme.teal,
                    title: "Wind picks up", detail: "gusts to \(mph(g)) \(unitSpeed())"))
        }

        // Pressure diving, the barometer's tell that the weather is about to turn.
        if let drop = coming.first(where: { ($0.pressureHPa ?? c.pressureHPa) <= c.pressureHPa - 5 }) {
            stops.append(
                Waypoint(
                    at: drop.time, isNow: false, icon: "barometer", tint: Theme.violet,
                    title: "Pressure dropping", detail: "weather turning"))
        }

        // A clear, dark, low-moon window, the night sky at its best.
        if let today = forecast.daily.first, (forecast.moon?.illumination ?? 1) <= 0.45,
            let star = coming.first(where: { $0.time > today.sunset && ($0.cloudCover ?? 100) <= 20 }) {
            stops.append(
                Waypoint(
                    at: star.time, isNow: false, icon: "moon.stars.fill", tint: Theme.purple,
                    title: "Clear night for stars", detail: "dark sky, low moon"))
        }

        // The coldest hour still ahead, framed by how cold it gets.
        if let low = coming.min(by: { $0.tempC < $1.tempC }) {
            let icon: String
            let title: String
            let tint: Color
            if low.tempC <= 0 {
                icon = "thermometer.snowflake"
                title = "Freeze, down to \(f(low.tempC))°"
                tint = Theme.blue
            } else if low.tempC <= 2.5 {
                icon = "snowflake"
                title = "Frost, low of \(f(low.tempC))°"
                tint = Theme.cyan
            } else {
                icon = "moon.zzz.fill"
                title = "Overnight low \(f(low.tempC))°"
                tint = Theme.purple
            }
            stops.append(Waypoint(at: low.time, isNow: false, icon: icon, tint: tint, title: title, detail: nil))
        }

        return Array(stops.sorted { $0.at < $1.at }.prefix(8))
    }

    // spell is the unbroken run of wet hours a slice opens with.
    private static func spell(_ hours: ArraySlice<HourlyPoint>) -> ArraySlice<HourlyPoint> {
        hours.prefix { $0.precipProb >= 25 }
    }

    // summary is the day's read in one plain-language line: the recommendation, not
    // just the weather. This is the wedge, so it leads the card.
    static func summary(for forecast: Forecast, lightning: Lightning? = nil) -> String {
        let c = forecast.current
        let now = Date()
        let cond = c.condition.lowercased()
        let coming = forecast.hourly.filter { $0.time > now && $0.time < now.addingTimeInterval(14 * 3600) }
        let pick = bestWindow(forecast, now: now)
        // An hour with a hazard is not one to send anyone out in.
        let window = pick?.trouble == nil ? pick : nil
        let windowAt = window.map { $0.at.placeHour }

        if let l = lightning, l.hasNext, l.next > now, l.next < now.addingTimeInterval(14 * 3600) {
            let t = l.next.placeHour
            if let window, let windowAt, window.at < l.next {
                return "Storms are due by \(t). Take the \(windowAt) window, and be under a roof before they arrive."
            }
            return "Storms are building by \(t). Stay close to cover and come in at the first thunder."
        }
        let wetIdx = coming.firstIndex { $0.precipProb >= 55 }
        let falling = fallingNow(c)
        // A few flakes are not worth the headline when something worse is coming.
        if let falling, falling != .flurries || wetIdx.map({ coming[$0].falling == .flurries }) ?? true {
            if falling != .flurries, let dry = coming.first(where: { $0.precipMM < rainRateMM && $0.precipProb < 25 }) {
                let t = dry.time.placeHour
                return "\(falling.now), and it lets up around \(t). Worth waiting for if you can."
            }
            var cal = Calendar.current
            cal.timeZone = PlaceClock.zone
            return falling.stays(hour: cal.component(.hour, from: now))
        }
        if let trouble = pick?.trouble { return trouble.line }
        if let wetIdx {
            let first = coming[wetIdx]
            // When the spell turns into something worse, say so too.
            let worst = spell(coming[wetIdx...]).filter { $0.precipProb >= 55 }
                .min { $0.falling.rawValue < $1.falling.rawValue } ?? first
            var line = "\(capFirst(cond)) now, \(first.falling.name) by \(first.time.placeHour)"
            if worst.falling != first.falling { line += ", \(worst.falling.name) by \(worst.time.placeHour)" }
            if worst.falling == .flurries { return line + "." }
            let dry = first.falling.isFrozen || worst.falling.isFrozen ? "" : "dry "
            return line + ". The \(dry)hours before it are the ones to use."
        }
        if let peak = coming.max(by: { feels($0) < feels($1) }), feels(peak) >= 32 {
            let pt = peak.time.placeHour
            if let windowAt {
                return "\(f(peak.tempC))° by \(pt), and the afternoon runs hot. \(windowAt) is the kinder hour to be out."
            }
            return "\(f(peak.tempC))° by \(pt). Shade, water, and an easy pace today."
        }
        if let low = coming.min(by: { $0.tempC < $1.tempC }), low.tempC <= 2 {
            return "Down to \(f(low.tempC))° today. Layers, a hat, and gloves if you will be out long."
        }
        if let window, window.title == "Best", let windowAt {
            return "Lovely around \(windowAt), \(window.detail ?? "mild and calm"). My pick for an hour outside."
        }
        if let windowAt {
            return "A quiet day. \(windowAt) is the best of it if you want an hour outside."
        }
        return "Calm and settled today. Nothing to plan around."
    }

    // countdown renders a compact wait until a stop, like "in 2h" or "in 15m".
    static func countdown(to date: Date) -> String {
        let s = Int(date.timeIntervalSinceNow)
        if s < 3600 { return "in \(max(1, s / 60))m" }
        return "in \(s / 3600)h"
    }

    // keyMoments picks the few upcoming moments worth planning around, ranked by
    // usefulness and capped small, then ordered by time. The present moment is
    // left out: the hero already shows what it is right now.
    static func keyMoments(for forecast: Forecast, lightning: Lightning? = nil) -> [Waypoint] {
        let upcoming = stops(for: forecast, lightning: lightning).filter { !$0.isNow }
        let top = upcoming.sorted { rank($0) < rank($1) }.prefix(3)
        return top.sorted { $0.at < $1.at }
    }

    // rank scores a stop by how much it changes a plan, most useful first. The
    // window and real hazards beat pretty sun events.
    private static func rank(_ w: Waypoint) -> Int {
        if w.trouble != nil { return 1 }
        if w.starts != nil { return 2 }
        if w.ends != nil { return 7 }
        switch w.icon {
        case "cloud.bolt.fill": return 0
        case "figure.walk": return 1
        case "thermometer.sun.fill": return 3
        case "thermometer.snowflake", "snowflake": return 3
        case "wind": return 4
        case "barometer": return 5
        case "thermometer.medium": return 6
        case "moon.stars.fill": return 8
        case "camera.fill": return 9
        case "sunset.fill", "sunrise.fill": return 10
        case "moon.zzz.fill": return 11
        default: return 12
        }
    }

    // brief gives a moment its tile copy: a short label and a plain read of what to
    // do about it, so the tile is advice at a glance, not a data point.
    static func brief(for w: Waypoint) -> (label: String, sub: String) {
        if let falling = w.starts { return (falling.label, falling.hint(rough: w.rough)) }
        if let falling = w.ends {
            guard falling.isFrozen else { return ("Clears", "sky reopens") }
            return (falling == .ice ? "Ice ends" : falling.ends, "mind the roads")
        }
        if let trouble = w.trouble { return (trouble.label, trouble.detail) }
        switch w.icon {
        case "figure.walk": return (w.title, w.detail ?? "best time to be out")
        case "cloud.bolt.fill": return ("Storms", "run for cover")
        case "thermometer.sun.fill": return peakTile(w.peak ?? 0)
        case "thermometer.medium": return ("Eases", w.detail ?? "it lets up")
        case "camera.fill": return ("Golden", "prime light")
        case "sunset.fill": return ("Sunset", "curtain call")
        case "sunrise.fill": return ("Sunrise", "up you get")
        case "moon.stars.fill": return ("Stars", "look up")
        case "barometer": return ("Turning", "trouble brews")
        case "wind": return ("Wind", w.detail ?? "hold your hat")
        case "thermometer.snowflake": return ("Freeze", "cover up")
        case "snowflake": return ("Frost", "bring 'em in")
        case "moon.zzz.fill": return ("Low", w.title.replacingOccurrences(of: "Overnight low ", with: ""))
        default: return ("Shift", w.detail ?? "sky moves")
        }
    }

    // peakTile words the warmest hour's tile by how warm it gets, so a cold day is
    // never told to hide from the heat.
    static func peakTile(_ tempC: Double, imperial: Bool = imperialUnits()) -> (label: String, sub: String) {
        let shown = "\(Int((imperial ? tempC * 1.8 + 32 : tempC).rounded()))°"
        switch fahrenheit(tempC) {
        case ..<50: return ("Warmest", "\(shown), still cold")
        case ..<85: return ("Warmest", "\(shown), the warm part")
        case ..<95: return ("Peak", "\(shown), find shade")
        default: return ("Peak", "\(shown), hide")
        }
    }

    // isHot reports a peak worth finding shade from.
    private static func isHot(_ tempC: Double) -> Bool { fahrenheit(tempC) >= 85 }

    // fahrenheit is a temperature in whole degrees Fahrenheit, as shown.
    private static func fahrenheit(_ c: Double) -> Int { Int((c * 1.8 + 32).rounded()) }

    // take is the skua's plain read on what a moment means, used where there is
    // room for a sentence, like the forecast graph on scrub.
    static func take(for w: Waypoint) -> String {
        if let trouble = w.trouble { return trouble.line }
        if let falling = w.starts { return falling.advice }
        if let falling = w.ends {
            switch falling {
            case .ice: return "It's done falling, not done being slick. Give the road time."
            case .heavySnow, .sleet, .snow, .flurries: return "\(falling.ends)."
            case .storm, .downpour, .rain: return "The sky clears again. Back out you go."
            }
        }
        switch w.icon {
        case "figure.walk": return "This is the good stuff. Get out before the day changes its mind."
        case "camera.fill": return "Golden hour. The light turns warm and soft. A fine time for a photograph."
        case "thermometer.sun.fill":
            return isHot(w.peak ?? 0)
                ? "The hottest part of the day. Shade, water, and an easy pace." : "The warmest part of the day."
        case "thermometer.medium": return "The heat lets up. A gentler time to be out."
        case "cloud.bolt.fill": return "A storm is close. Get under a roof and let it pass."
        case "sunrise.fill": return "Sunrise. New day, same sharp beak."
        case "sunset.fill": return "Sunset. Catch the last golden light on the way down."
        case "moon.stars.fill": return "Dark, clear, low moon. Look up, the good show is free tonight."
        case "barometer": return "Barometer's diving. Something's brewing out there, mark my words."
        case "wind": return "The wind picks up. Tuck away anything loose."
        case "thermometer.snowflake": return "Hard freeze. Cover the plants and wrap the pipes."
        case "snowflake": return "Frost creeping in. Bring the tender things inside before it bites them."
        case "moon.zzz.fill": return "Coldest hour of the night. A good night for an extra blanket."
        default: return "Something shifts here. I'll let you know if it turns rough."
        }
    }

    // trouble is the pick from hours that all have a hazard, nil when one is free or
    // there are none. The lowest chance wins, then the milder hazard, then comfort.
    static func trouble(in hours: [HourlyPoint], comfort: (HourlyPoint) -> Double) -> Trouble? {
        let risks = hours.compactMap { h in h.hazard.map { (hour: h, hazard: $0) } }
        guard !risks.isEmpty, risks.count == hours.count else { return nil }
        let fair = risks.filter { $0.hour.precipProb < $0.hazard.falling.roughChance }
        let least = fair.min {
            ($0.hour.precipProb, -$0.hazard.rawValue, -comfort($0.hour))
                < ($1.hour.precipProb, -$1.hazard.rawValue, -comfort($1.hour))
        }
        if let least { return .risky(least.hazard, chance: least.hour.precipProb, at: least.hour.time) }
        let counts = Dictionary(grouping: risks, by: \.hazard).mapValues(\.count)
        return Hazard.allCases.min { (-(counts[$0] ?? 0), $0.rawValue) < (-(counts[$1] ?? 0), $1.rawValue) }
            .map { .stayIn($0) }
    }

    // bestHour is the most comfortable daylight hour still ahead of a moment, or the
    // trouble with all of them: the stop the card and the watch complication both show.
    static func bestHour(for forecast: Forecast, now: Date = Date()) -> Waypoint? {
        bestWindow(forecast, now: now)
    }

    // bestWindow is the single most useful stop: when to actually be outside. It
    // returns the most comfortable daylight hour ahead and names it honestly, from a
    // genuine best window to the least-brutal hour of a hot day. When every hour has a
    // hazard it names the least risky one, or says to stay in.
    private static func bestWindow(_ forecast: Forecast, now: Date) -> Waypoint? {
        guard let today = forecast.daily.first else { return nil }
        let daylight = forecast.hourly.filter {
            $0.time > now.addingTimeInterval(1800)
                && $0.time < now.addingTimeInterval(15 * 3600)
                && $0.time >= today.sunrise && $0.time <= today.sunset
        }
        if let trouble = trouble(in: daylight, comfort: comfortScore), let first = daylight.first {
            var at = first.time
            if case .risky(_, _, let hour) = trouble { at = hour }
            return Waypoint(
                at: at, isNow: false, icon: trouble.hazard.falling.icon, tint: trouble.tint,
                title: trouble.title, detail: trouble.detail, trouble: trouble)
        }
        // A Good hour over by sunset comes first, then any hour free of trouble, then
        // sleet, which is wet and slick but no reason to stay in.
        let good = daylight.filter { $0.isGood && $0.isOver(by: today.sunset) }
        let free = good.isEmpty ? daylight.filter { !$0.isTrouble } : good
        let safe = free.isEmpty ? daylight.filter { $0.hazard == nil } : free
        guard let best = safe.max(by: { comfortScore($0) < comfortScore($1) })
        else { return nil }
        let dayPeak = daylight.map { feels($0) }.max() ?? feels(best)
        let dayLow = daylight.map { feels($0) }.min() ?? feels(best)
        let wind = mph(best.windKph) < 12 ? "calm" : "breezy"
        let title: String
        let detail: String
        if let wet = best.wetPick {
            title = "Window"
            detail = "\(f(best.tempC))°, \(wet)"
        } else if dayPeak >= 32 {
            title = "Coolest"
            detail = "\(f(best.tempC))°, and that's the mercy on offer"
        } else if dayLow <= 6 {
            title = "Mildest"
            detail = "\(f(best.tempC))°, least frozen you'll get"
        } else if best.isGood, comfortScore(best) >= 60 {
            title = "Best"
            detail = "\(f(best.tempC))°, \(wind), the day showing off"
        } else {
            title = "Window"
            detail = "\(f(best.tempC))°, \(wind), best on the menu"
        }
        return Waypoint(
            at: best.time, isNow: false, icon: "figure.walk", tint: Theme.green,
            title: title, detail: detail)
    }

    // comfortScore rates an hour for being outside, best near a mild, dry, calm,
    // low-sun window.
    private static func comfortScore(_ h: HourlyPoint) -> Double {
        var score = 100.0
        score -= abs(feels(h) - 21) * 3
        score -= Double(h.precipProb)
        score -= max(0, h.windKph - 25) * 0.5
        if let uv = h.uvIndex { score -= max(0, uv - 6) * 2 }
        return score
    }

    // feels is the apparent temperature in Celsius, falling back to the dry bulb.
    private static func feels(_ h: HourlyPoint) -> Double { h.apparentTempC ?? h.tempC }

    // feels is the apparent temperature for the current conditions.
    private static func feels(_ c: Current) -> Double { c.apparentTempC }

    // uvBurnMinutes estimates minutes for fair skin to burn at a UV index.
    private static func uvBurnMinutes(_ uv: Double) -> Int {
        max(10, Int(200.0 / max(1, uv)))
    }

    // capFirst uppercases the first letter of a string.
    private static func capFirst(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.uppercased() + s.dropFirst()
    }

    // rainRateMM is the precipitation rate in millimeters at or above which it counts
    // as raining, whatever the condition string says.
    static let rainRateMM = 0.5

    // fallingNow is what is coming down right now, nil when it is dry. A measurable
    // rate counts even when the condition string lags.
    static func fallingNow(_ c: Current) -> Falling? {
        let named = skyFamily(c.condition) == "rain" || HourKind(condition: c.condition, precipMM: 0) != nil
        return named || c.precipMM >= rainRateMM ? Falling(condition: c.condition, precipMM: c.precipMM) : nil
    }

    // skyFamily buckets a condition for change detection.
    private static func skyFamily(_ condition: String) -> String {
        let c = condition.lowercased()
        if c.contains("thunder") { return "storm" }
        if c.contains("rain") || c.contains("drizzle") || c.contains("shower") { return "rain" }
        if c.contains("snow") || c.contains("sleet") { return "snow" }
        if c.contains("fog") || c.contains("mist") { return "fog" }
        if c.contains("overcast") || c.contains("cloud") { return "clouds" }
        return "clear"
    }
}
