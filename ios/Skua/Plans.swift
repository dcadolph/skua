import CoreLocation
import Foundation
import SwiftUI

// PlanKind is the flavor of a plan, driving its icon and the bird's advice.
enum PlanKind: String, Codable, CaseIterable, Identifiable {
    case run, ride, hike, camp, swim, trip, event

    var id: String { rawValue }

    // icon marks the kind.
    var icon: String {
        switch self {
        case .run: return "figure.run"
        case .ride: return "bicycle"
        case .hike: return "figure.hiking"
        case .camp: return "tent.fill"
        case .swim: return "figure.open.water.swim"
        case .trip: return "airplane"
        case .event: return "star.fill"
        }
    }

    // tint colors the kind.
    var tint: Color {
        switch self {
        case .run: return Theme.green
        case .ride: return Theme.teal
        case .hike: return Theme.amber
        case .camp: return Theme.purple
        case .swim: return Theme.rain
        case .trip: return Theme.cyan
        case .event: return Theme.yellow
        }
    }

    // label names the kind.
    var label: String { rawValue.capitalized }
}

// Plan is one thing you intend to do in the weather.
struct Plan: Codable, Identifiable, Equatable {
    var id: UUID
    // title is your name for it.
    var title: String
    // kind flavors the advice.
    var kind: PlanKind
    // start is when it begins.
    var start: Date
    // hours is how long it runs.
    var hours: Int
    // place pins a saved location, nil meaning wherever you are.
    var place: SavedPlace?

    // end is when it wraps.
    var end: Date { start.addingTimeInterval(Double(hours) * 3600) }

    // whenText renders the window compactly.
    var whenText: String {
        if hours >= 24 {
            let endDay = start.addingTimeInterval(Double(hours - 1) * 3600)
            return "\(start.formatted(.dateTime.month(.abbreviated).day())) to \(endDay.formatted(.dateTime.month(.abbreviated).day()))"
        }
        if Calendar.current.isDateInToday(start) {
            return "Today \(start.formatted(date: .omitted, time: .shortened))"
        }
        return start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour())
    }
}

// PlanVerdict is the bird's read on a plan's window.
struct PlanVerdict {
    // grade is Good, Fair, or Rough.
    let grade: String
    // hazard is what earned the grade: storm, ice, heavySnow, downpour, rain, sleet,
    // snow, heat, wind, or cold, else showers, flurries, fog, or clear.
    let hazard: String
    // color matches the grade.
    let color: Color
    // line is the bird's call.
    let line: String
    // lo and hi bound the display temperatures for the window.
    let lo: Int
    let hi: Int
    // falls names the falling weather to show beside the grade: rain, thunder, snow,
    // sleet, or ice.
    let falls: String
    // chance is how likely that is.
    let chance: Int
    // gustMax is the peak gust in display units.
    let gustMax: Int
    // uvMax is the peak UV.
    let uvMax: Double
}

// PlansStore persists the plans.
@MainActor
final class PlansStore: ObservableObject {
    // plans is the list, soonest first.
    @Published var plans: [Plan] {
        didSet { save() }
    }

    private static let storageKey = "skua.plans"

    init() {
        plans = Self.saved()
    }

    // reload re-reads the plans after they change on another device.
    func reload() {
        plans = Self.saved()
    }

    // saved decodes the stored plans in time order, empty when there are none.
    private static func saved() -> [Plan] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
            let saved = try? JSONDecoder().decode([Plan].self, from: data)
        else { return [] }
        return saved.sorted { $0.start < $1.start }
    }

    // add inserts a plan in time order.
    func add(_ plan: Plan) {
        plans.append(plan)
        plans.sort { $0.start < $1.start }
    }

    // remove drops a plan.
    func remove(_ id: UUID) {
        plans.removeAll { $0.id == id }
    }

    // shift moves a plan's start by the given hours and reorders the list.
    func shift(_ id: UUID, byHours hours: Int) {
        guard let i = plans.firstIndex(where: { $0.id == id }) else { return }
        plans[i].start = plans[i].start.addingTimeInterval(Double(hours) * 3600)
        plans.sort { $0.start < $1.start }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(plans) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

// WindowStats are the hazard-relevant peaks and floors across a set of hours.
struct WindowStats {
    // tempMinC is the lowest temperature in the window.
    let tempMinC: Double
    // tempMaxC is the highest temperature in the window.
    let tempMaxC: Double
    // feelsMaxC is the highest apparent temperature in the window.
    let feelsMaxC: Double
    // falling is the peak chance of anything falling, snow included.
    let falling: Int
    // gustKph is the peak gust.
    let gustKph: Double
    // uv is the peak UV index.
    let uv: Double
    // rain is the peak chance among hours without snow, sleet, or ice.
    let rain: Int
    // kinds is the peak chance of each kind of falling weather in the window.
    let kinds: [HourKind: Int]
    // fog is whether any hour is foggy.
    var fog = false

    // likeliest is the chance of each sort of falling weather by name, however
    // slim, in the order the grades rank them.
    var likeliest: [(name: String, chance: Int)] = []

    // shown is the falling weather to put beside a grade: the hazard's own name and
    // chance when it is something that falls, so the number never argues with her
    // line, and what is likeliest to fall when it is not.
    func shown(for hazard: String) -> (name: String, chance: Int) {
        switch hazard {
        case "rain", "showers": return ("rain", rain)
        case "flurries": return ("snow", max(kinds[.snow] ?? 0, kinds[.flurries] ?? 0))
        default:
            if let kind = HourKind(rawValue: hazard) { return (kind.word, kinds[kind] ?? 0) }
        }
        // max keeps the last of equals, so the list runs backward to keep the first.
        return likeliest.reversed().max { $0.chance < $1.chance } ?? ("rain", 0)
    }
}

// windowHours is the forecast hours a window gets: every hour it touches, from
// the hour it starts in through the hour it ends in, leaving out hours already
// gone. The agenda, the flight plan, and the detail sheets all read a window
// through it, so one event never shows two answers.
func windowHours(_ fc: Forecast, start: Date, end: Date, now: Date = Date()) -> [HourlyPoint] {
    let from = max(start, now)
    let to = max(end, from.addingTimeInterval(1))
    return fc.hourly.filter { $0.time < to && $0.time.addingTimeInterval(3600) > from }
}

// windowStats pulls the hazard peaks from a set of hours, nil when empty.
func windowStats(_ hours: [HourlyPoint]) -> WindowStats? {
    guard !hours.isEmpty else { return nil }
    let temps = hours.map(\.tempC)
    let feels = hours.compactMap(\.apparentTempC)
    var kinds: [HourKind: Int] = [:]
    for h in hours { if let k = h.kind { kinds[k] = max(kinds[k] ?? 0, h.precipProb) } }
    return WindowStats(
        tempMinC: temps.min() ?? 20,
        tempMaxC: temps.max() ?? 20,
        feelsMaxC: feels.max() ?? temps.max() ?? 20,
        falling: hours.map(\.precipProb).max() ?? 0,
        gustKph: hours.compactMap(\.windGustKph).max() ?? 0,
        uv: hours.compactMap(\.uvIndex).max() ?? 0,
        rain: hours.filter { !($0.kind?.isFrozen ?? false) }.map(\.precipProb).max() ?? 0,
        kinds: kinds,
        fog: hours.contains(where: \.isFoggy),
        likeliest: ranked(hours.map { (HourKind(condition: $0.condition, precipMM: $0.precipMM), $0.precipProb) }))
}

// ranked is the peak chance of each sort of falling weather by name, in the order
// the grades rank them. An hour or a day of no named kind counts as rain.
private func ranked(_ falls: [(kind: HourKind?, chance: Int)]) -> [(name: String, chance: Int)] {
    ["thunder", "ice", "snow", "rain", "sleet"].compactMap { name in
        falls.filter { ($0.kind?.word ?? "rain") == name }.map(\.chance).max().map { (name, $0) }
    }
}

// dayKind is the thunder or frozen weather a whole day is named for, nil for any
// other day. Heavy snow counts as snow, since a day's row does not say which hour it
// falls in, and a downpour stays on chance alone for the same reason.
private func dayKind(_ day: DailyPoint) -> HourKind? {
    guard day.precipProb >= showerChance, let k = HourKind(condition: day.condition, precipMM: 0), k != .downpour
    else { return nil }
    return k == .heavySnow ? .snow : k
}

// dayKinds is the peak chance of thunder and each kind of frozen weather across daily
// rows.
func dayKinds(_ days: [DailyPoint]) -> [HourKind: Int] {
    var kinds: [HourKind: Int] = [:]
    for d in days { if let k = dayKind(d) { kinds[k] = max(kinds[k] ?? 0, d.precipProb) } }
    return kinds
}

// dayFalls is what may fall across daily rows.
func dayFalls(_ days: [DailyPoint]) -> [(name: String, chance: Int)] {
    ranked(days.map { (HourKind(condition: $0.condition, precipMM: 0), $0.precipProb) })
}

// dayRain is the peak chance among daily rows without snow, sleet, or ice.
func dayRain(_ days: [DailyPoint]) -> Int {
    days.filter { !(dayKind($0)?.isFrozen ?? false) }.map(\.precipProb).max() ?? 0
}

// gradeFromStats grades each hazard on its own and takes the worst, the earlier
// row winning a tie, so the hazard it names is the one that earned the grade.
// Showers, flurries, and fog change the words and never the grade.
func gradeFromStats(_ s: WindowStats) -> (grade: String, hazard: String, rough: Bool) {
    func chance(_ k: HourKind) -> Int { s.kinds[k] ?? 0 }
    let rows: [(hazard: String, fair: Bool, rough: Bool)] = [
        ("storm", chance(.storm) >= 30, chance(.storm) >= 50),
        ("ice", chance(.ice) >= 30, chance(.ice) >= 50),
        ("heavySnow", chance(.heavySnow) >= 30, chance(.heavySnow) >= 50),
        ("downpour", chance(.downpour) >= 30, chance(.downpour) >= 60),
        ("rain", s.rain >= 50, s.rain >= 60),
        ("sleet", chance(.sleet) >= 30, chance(.sleet) >= 60),
        ("snow", chance(.snow) >= 50, false),
        ("heat", s.feelsMaxC >= 36, s.feelsMaxC >= 38),
        ("wind", s.gustKph >= 50, s.gustKph >= 60),
        ("cold", s.tempMinC <= 0, s.tempMinC <= -8),
    ]
    if let worst = rows.first(where: \.rough) { return ("Rough", worst.hazard, true) }
    if let worst = rows.first(where: \.fair) { return ("Fair", worst.hazard, false) }
    if s.rain >= showerChance { return ("Good", "showers", false) }
    if chance(.snow) > 0 || chance(.flurries) > 0 { return ("Good", "flurries", false) }
    return ("Good", s.fog ? "fog" : "clear", false)
}

// tempRange writes a low and a high as shown, one number when they round to the same.
func tempRange(_ lo: Int, _ hi: Int, joint: String = " to ") -> String {
    lo == hi ? "\(lo)°" : "\(lo)°\(joint)\(hi)°"
}

// gradeColor maps a grade to its color.
func gradeColor(_ grade: String) -> Color {
    grade == "Good" ? Theme.green : grade == "Fair" ? Theme.amber : Theme.warn
}

// statsScore rates a window higher when it is drier, calmer, and milder, so two
// candidate windows can be compared.
func statsScore(_ s: WindowStats) -> Double {
    var score = 100.0
    score -= Double(s.falling) * 1.2
    let toll: [HourKind: Double] = [.storm: 40, .ice: 40, .heavySnow: 40, .downpour: 25, .sleet: 25, .snow: 10]
    score -= s.kinds.keys.compactMap { toll[$0] }.max() ?? 0
    if s.feelsMaxC > 30 { score -= (s.feelsMaxC - 30) * 3 }
    if s.tempMinC < 5 { score -= (5 - s.tempMinC) * 2.5 }
    if s.gustKph > 30 { score -= (s.gustKph - 30) * 0.7 }
    if s.uv > 7 { score -= (s.uv - 7) * 1.5 }
    return score
}

// gradeWindow grades one time window from an already-fetched forecast, falling
// back to the daily rows beyond the hourly horizon.
func gradeWindow(_ fc: Forecast, start: Date, end: Date, kind: PlanKind) -> PlanVerdict? {
    var stats = windowStats(windowHours(fc, start: start, end: end))
    if stats == nil {
        let days = fc.daily.filter { $0.date >= start.addingTimeInterval(-86400) && $0.date <= end }
        guard !days.isEmpty else { return nil }
        stats = WindowStats(
            tempMinC: days.map(\.lowC).min() ?? 20,
            tempMaxC: days.map(\.highC).max() ?? 20,
            feelsMaxC: days.compactMap(\.apparentHighC).max() ?? (days.map(\.highC).max() ?? 20),
            falling: days.map(\.precipProb).max() ?? 0,
            gustKph: days.compactMap(\.windGustMaxKph).max() ?? 0,
            uv: days.map(\.uvIndexMax).max() ?? 0,
            rain: dayRain(days), kinds: dayKinds(days), likeliest: dayFalls(days))
    }
    guard let s = stats else { return nil }
    let g = gradeFromStats(s)
    let falls = s.shown(for: g.hazard)
    return PlanVerdict(
        grade: g.grade, hazard: g.hazard, color: gradeColor(g.grade),
        line: planLine(kind: kind, hazard: g.hazard, rough: g.rough),
        lo: f(s.tempMinC), hi: f(s.tempMaxC),
        falls: falls.name, chance: falls.chance, gustMax: mph(s.gustKph), uvMax: s.uv)
}

// gradeEvent grades a calendar event like a plan, but reads the window as an arc
// and advises coping instead of rescheduling, since an event on your calendar
// usually cannot simply move.
func gradeEvent(_ fc: Forecast, event: CalEvent) -> PlanVerdict? {
    guard let v = gradeWindow(fc, start: event.start, end: event.end, kind: .event) else { return nil }
    return PlanVerdict(
        grade: v.grade, hazard: v.hazard, color: v.color,
        line: eventLine(fc, start: event.start, end: event.end, base: v),
        lo: v.lo, hi: v.hi, falls: v.falls, chance: v.chance, gustMax: v.gustMax, uvMax: v.uvMax)
}

// eventLine reads a calendar event's window as an arc: how it starts, where it
// heads, and how to cope. It leads with survival, not a reschedule, and offers a
// shift only as a soft option, since the event may be fixed.
func eventLine(_ fc: Forecast, start: Date, end: Date, base v: PlanVerdict, now: Date = Date()) -> String {
    let hours = windowHours(fc, start: start, end: end, now: now)
    guard let first = hours.first,
        let peak = hours.max(by: { $0.tempC < $1.tempC }),
        let stats = windowStats(hours) else { return v.line }
    let g = gradeFromStats(stats)
    let startT = f(first.tempC)
    let peakT = f(peak.tempC)
    let peakWhen = peak.time.placeHour
    let risesIntoIt = peak.tempC - first.tempC >= 4

    if let line = frozenLine(hazard: g.hazard, rough: g.rough) { return line }
    switch g.hazard {
    case "storm":
        return g.rough
            ? "Thunderstorms sit right on it. Have a roof picked out, and go in at the first rumble."
            : "A thunderstorm could roll through. Know where you'd duck inside, and go at the first rumble."
    case "downpour":
        return g.rough
            ? "This one's a soaker. Pack real cover, and keep a dry change of clothes in the car."
            : "It might miss you. If it doesn't, it'll pour, so bring the real rain gear."
    case "fog":
        guard let foggy = hours.first(where: \.isFoggy) else { return v.line }
        if foggy.time > first.time {
            return "Fog settles in around \(foggy.time.placeHour). Take the road slow on the way home."
        }
        return start <= now
            ? "Foggy out there now. Take the road slow on the way home."
            : "Foggy getting there. Leave a little early and take the road slow."
    case "heat":
        return risesIntoIt
            ? "Starts easy near \(startT)°, then bakes to \(peakT)° by \(peakWhen). Dress light, keep water close, and slide it earlier if the time's loose."
            : "Hot the whole block, up to \(peakT)°. Shade, water, and dress for it."
    case "rain":
        return g.rough
            ? "Rain sits right on it. You're likely locked in, so pack real cover and mind the footing."
            : "Showers drift through. Stash a jacket and carry on."
    case "showers":
        return "A shower could wander by. Tuck a jacket in your bag and carry on."
    case "wind":
        return g.rough
            ? "Gusts kick up mid-event. Pin down anything loose and brace."
            : "Breezy across it, nothing you can't handle."
    case "cold":
        return g.rough
            ? "Hard cold sits over it, down to \(f(stats.tempMinC))°. Layer up; it's not moving and neither is the chill."
            : "Chilly the whole way. Bring the real coat."
    default:
        return "Sky's on your side for this one. Go do your thing."
    }
}

// frozenLine is what she says about snow, sleet, or ice over an event, nil for any
// other hazard.
func frozenLine(hazard: String, rough: Bool) -> String? {
    switch hazard {
    case "ice":
        return rough
            ? "Ice on everything for this one. If it can wait, let it. If it can't, leave early and go slow."
            : "Rain could freeze where it lands. Check the road before you go, and walk like me, slow and flat-footed."
    case "heavySnow":
        return rough
            ? "Heavy snow right through it. Boots, the warm coat, and twice the time to get there."
            : "It could miss you, or it could really snow. Put your boots by the door and leave early."
    case "sleet":
        return rough
            ? "Sleet sits right on it. It stings and it's slick, so cover up and mind your feet."
            : "Sleet could rattle through. Hood up, and watch for slick steps."
    case "snow": return "Snow's likely for this one. Boots, a warm coat, and a few extra minutes on the road."
    case "flurries": return "A few flakes could drift by. Stick out your tongue and carry on."
    default: return nil
    }
}

// ShiftSuggestion is the bird's better time for a plan, a signed hour shift.
struct ShiftSuggestion {
    // deltaHours is how far to move the start, positive for later.
    let deltaHours: Int
    // line is the bird's pitch for the move.
    let line: String
    // grade is the grade at the shifted window.
    let grade: String
    // color matches the shifted grade.
    let color: Color
}

// TideNote is the coastal water read for a swim window.
struct TideNote {
    // line is the tide call.
    let line: String
    // color matches the call's mood.
    let color: Color
}

// PlanScout is the full read on a plan: its verdict, an optional better time,
// and, for coastal swims, the tide.
struct PlanScout {
    // verdict grades the chosen window.
    let verdict: PlanVerdict
    // suggestion is a better nearby start, when one clearly beats the choice.
    let suggestion: ShiftSuggestion?
    // tide is the water read for coastal swims.
    let tide: TideNote?
}

// scoutPlan fetches the forecast once, grades the window, hunts an hour or two
// away for a better start, and reads the tide for coastal swims.
func scoutPlan(_ plan: Plan, fallback: CLLocationCoordinate2D) async -> PlanScout? {
    let lat = plan.place?.lat ?? fallback.latitude
    let lon = plan.place?.lon ?? fallback.longitude
    guard let fc = try? await SkuaClient.shared.forecast(lat: lat, lon: lon) else { return nil }
    guard let verdict = gradeWindow(fc, start: plan.start, end: plan.end, kind: plan.kind) else { return nil }

    let suggestion = bestShift(fc, plan: plan)

    var tide: TideNote?
    if plan.kind == .swim,
        let t = try? await SkuaClient.shared.tides(lat: lat, lon: lon), t.available, !t.events.isEmpty {
        tide = tideNote(t, start: plan.start, end: plan.end)
    }
    return PlanScout(verdict: verdict, suggestion: suggestion, tide: tide)
}

// bestShift looks an hour or two on either side of a sub-daily plan for a
// clearly better window and pitches the move when it finds one. It never offers
// a window with a worse grade.
func bestShift(_ fc: Forecast, plan: Plan) -> ShiftSuggestion? {
    guard plan.hours < 24 else { return nil }
    let baseHours = windowHours(fc, start: plan.start, end: plan.end)
    guard let base = windowStats(baseHours) else { return nil }
    let baseScore = statsScore(base)
    let ranks = ["Good": 0, "Fair": 1, "Rough": 2]
    let baseRank = ranks[gradeFromStats(base).grade] ?? 0

    var best: (delta: Int, stats: WindowStats, score: Double)?
    for delta in [-2, -1, 1, 2] {
        let shiftedStart = plan.start.addingTimeInterval(Double(delta) * 3600)
        let shiftedEnd = plan.end.addingTimeInterval(Double(delta) * 3600)
        if shiftedStart < Date() { continue }
        let hours = windowHours(fc, start: shiftedStart, end: shiftedEnd)
        guard hours.count >= baseHours.count, let stats = windowStats(hours),
            (ranks[gradeFromStats(stats).grade] ?? 0) <= baseRank
        else { continue }
        let score = statsScore(stats)
        if best == nil || score > best!.score { best = (delta, stats, score) }
    }
    guard let b = best, b.score > baseScore + 12 else { return nil }
    let g = gradeFromStats(b.stats)
    return ShiftSuggestion(
        deltaHours: b.delta, line: shiftReason(delta: b.delta, base: base, shifted: b.stats),
        grade: g.grade, color: gradeColor(g.grade))
}

// shiftReason names the biggest reason a shifted window beats the chosen one.
func shiftReason(delta: Int, base: WindowStats, shifted: WindowStats) -> String {
    let when: String
    switch delta {
    case 1: when = "an hour later"
    case -1: when = "an hour earlier"
    case let d where d > 0: when = "\(d) hours later"
    default: when = "\(-delta) hours earlier"
    }
    if min(base.rain - shifted.rain, base.falling - shifted.falling) >= 20 { return "Go \(when), the rain clears by then." }
    if base.feelsMaxC - shifted.feelsMaxC >= 3 { return "Go \(when), the heat backs off." }
    if base.gustKph - shifted.gustKph >= 12 { return "Go \(when), the wind settles." }
    if shifted.tempMinC - base.tempMinC >= 3 { return "Go \(when), it warms up a touch." }
    return "Go \(when), the window looks kinder."
}

// tideNote reads the water for a swim window: which extreme lands nearest, and
// whether that means easy depth or a shallow, rocky wade.
func tideNote(_ tides: Tides, start: Date, end: Date) -> TideNote? {
    let mid = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
    guard let nearest = tides.events.min(by: {
        abs($0.time.timeIntervalSince(mid)) < abs($1.time.timeIntervalSince(mid))
    }) else { return nil }
    let at = nearest.time.placeTime
    let near = nearest.time >= start.addingTimeInterval(-3600)
        && nearest.time <= end.addingTimeInterval(3600)
    if nearest.isHigh {
        return TideNote(
            line: near ? "High tide around \(at), deep and easy water." : "Tide runs high near \(at).",
            color: Theme.cyan)
    }
    return TideNote(
        line: near ? "Low tide around \(at), shallow and rocky, wade with care." : "Tide runs low near \(at).",
        color: Theme.amber)
}

// planLine is the bird's call for a plan, by hazard and severity.
func planLine(kind: PlanKind, hazard: String, rough: Bool) -> String {
    switch hazard {
    case "storm":
        return "Thunder's in the picture. Move it if you can, and go in at the first rumble if you can't."
    case "downpour":
        return "It might miss you. If it doesn't, it'll pour. Slide it to a drier hour if you can."
    case "fog":
        return "Dry, but foggy. Take the road slow."
    case "ice":
        return "Ice is in the picture. Move this one if you can."
    case "heavySnow":
        return "Heavy snow could land on it. Move it if you can, or give yourself twice the time."
    case "sleet":
        return "Sleet's about. A drier hour would be kinder."
    case "snow":
        return "Snowy, but doable. Boots and a warm coat."
    case "flurries":
        return "A few flakes, nothing more. Go."
    case "rain":
        if kind == .camp { return rough ? "Heavy rain on the tent all night. A drier weekend would be kinder." : "Pack the rain fly. The sky has opinions." }
        if kind == .trip { return rough ? "Pack for wet. The sky there is committed." : "Bring a jacket that means it." }
        if kind == .swim { return "You are getting wet regardless. The rain barely counts." }
        return rough ? "Steady rain right through it. Another day would be drier." : "Rain could come by. Have a dry plan ready."
    case "showers":
        if kind == .camp { return "A shower might drift over. Pitch the rain fly anyway." }
        if kind == .swim { return "A passing shower, maybe. A swim is wet either way." }
        return "A shower might drift through. Keep a jacket handy."
    case "heat":
        if kind == .run { return rough ? "Too hot for a run then. Dawn is cooler, so go early." : "A hot one. Water, shade, and an easy pace." }
        if kind == .camp { return rough ? "Very hot at camp. Pitch in the shade, near water." : "Warm trip. Shade matters more than views." }
        if kind == .swim { return "Hot out, cool water. Best seat in the house." }
        return rough ? "Dangerous heat in that window. Move it if you can." : "It will be hot. Plan around the peak."
    case "wind":
        if kind == .swim { return rough ? "Wind is chopping the water up. Sit this one out." : "Some chop out there, but swimmable." }
        return rough ? "Gusts strong enough to take your hat. Hold on to it." : "Blustery. Tuck away anything loose."
    case "cold":
        if kind == .swim { return rough ? "That water is cold enough to take your breath away. Wear a wetsuit, or wait for warmer water." : "Bracing dip. Quick in, quick out." }
        return rough ? "Deep cold. Wear every warm layer you have." : "Cold snap. Bring the real jacket."
    default:
        switch kind {
        case .run: return "Perfect flying weather. Go stretch those legs."
        case .ride: return "Clean air, smooth skies. Ride it."
        case .hike: return "The trail wins today. Go."
        case .camp: return "The sky will behave. Pitch it."
        case .swim: return "Flat, clear, and inviting. Get in the water."
        case .trip: return "The weather is cooperating. Safe travels."
        case .event: return "The sky signed off on this one."
        }
    }
}

// relativeStarts are one-tap presets for a plan's start time, so scheduling is a
// tap instead of a date-picker slog.
func relativeStarts() -> [(label: String, date: Date)] {
    let cal = Calendar.current
    let now = Date()
    var out: [(String, Date)] = [("In 1 hour", now.addingTimeInterval(3600))]
    if let evening = cal.date(bySettingHour: 18, minute: 0, second: 0, of: now) {
        out.append(("This evening", evening > now ? evening : cal.date(byAdding: .day, value: 1, to: evening) ?? evening))
    }
    if let tomorrow = cal.date(byAdding: .day, value: 1, to: now),
        let morning = cal.date(bySettingHour: 8, minute: 0, second: 0, of: tomorrow) {
        out.append(("Tomorrow AM", morning))
    }
    if let weekend = nextWeekendMorning(from: now, cal: cal) {
        out.append(("This weekend", weekend))
    }
    return out
}

// nextWeekendMorning is the coming Saturday at 9 AM.
func nextWeekendMorning(from now: Date, cal: Calendar) -> Date? {
    for add in 0...7 {
        guard let day = cal.date(byAdding: .day, value: add, to: now) else { continue }
        if cal.component(.weekday, from: day) == 7,
            let at = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day), at > now {
            return at
        }
    }
    return nil
}
