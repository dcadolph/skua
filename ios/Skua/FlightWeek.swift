import SwiftUI

// DayPlan is the skua's read on one upcoming day: its one-word character, a grade,
// the raw day behind it, and the most comfortable daylight hour to be out. The week
// strip renders a row per day and taps into a fuller read.
struct DayPlan: Identifiable {
    // day is the raw daily forecast this reads.
    let day: DailyPoint
    // label is the day's character in a word shown in the strip, like Scorcher or
    // Clear. It varies across a run of similar days so a hot week is not one word
    // repeated down the list.
    var label: String
    // category is the day's canonical character, stable where label varies. It
    // drives the voice lines and the week read.
    let category: String
    // tint colors the character.
    let tint: Color
    // hazard is what earned the day its grade.
    let hazard: String
    // grade is Good, Fair, or Rough, from the day's window.
    let grade: String
    // score ranks the day against the others, higher being kinder to be out in.
    let score: Double
    // best is the daylight hour to be out in, when the hourly reaches that far and there
    // is one.
    let best: HourlyPoint?
    // trouble is set when every daylight hour has a hazard.
    let trouble: Trouble?
    // staysIn reports a day with no hour to go out in.
    var staysIn: Bool { trouble?.staysIn ?? false }
    var id: Date { day.date }
    // date is when the day is, for naming and ordering.
    var date: Date { day.date }
}

// FlightWeek reads the days past today as small arcs: which day to bank on, which
// to dodge, and a per-day character and window. It lives app-side because it leans
// on the plan-grading engine, which the widget target does not compile.
enum FlightWeek {
    // upcoming is how many days past today the week reads.
    private static let upcoming = 6

    // plans reads the days past today into per-day arcs. Today is left out: the
    // flight-plan tiles above already fly it. Capped for a clean strip.
    static func plans(for forecast: Forecast) -> [DayPlan] {
        let base = Array(forecast.daily.dropFirst().prefix(upcoming)).map { day -> DayPlan in
            let stats = WindowStats(
                tempMinC: day.lowC, tempMaxC: day.highC,
                feelsMaxC: day.apparentHighC ?? day.highC,
                falling: day.precipProb,
                gustKph: day.windGustMaxKph ?? day.windMaxKph ?? 0,
                uv: day.uvIndexMax,
                rain: dayRain([day]), kinds: kinds(of: day, in: forecast))
            let graded = gradeFromStats(stats)
            let mark = character(hazard: graded.hazard, rough: graded.rough, stats: stats, day: day)
            let pick = bestDaylightHour(for: day, in: forecast)
            return DayPlan(
                day: day, label: mark.label, category: mark.label, tint: mark.tint,
                hazard: graded.hazard, grade: graded.grade, score: statsScore(stats),
                best: pick.hour, trouble: pick.trouble)
        }
        return varyLabels(base)
    }

    // downpourDayMM is the day's rain at and above which a row with no hours behind it
    // reads as a downpour day.
    private static let downpourDayMM = 25.0

    // kinds is the falling weather a day's own row names, storms and heavy snow
    // included, since the strip speaks for the whole day and not an hour. A downpour
    // comes from the day's hours when the forecast has them all, since a day's total
    // passes an hour's line in ordinary rain.
    private static func kinds(of day: DailyPoint, in forecast: Forecast) -> [HourKind: Int] {
        guard day.precipProb >= showerChance else { return [:] }
        let named = HourKind(condition: day.condition, precipMM: 0)
        if let named, named != .downpour { return [named: day.precipProb] }
        let hours = allHours(of: day, in: forecast)
        // A day the clocks change can be an hour short.
        let pours = hours.count >= 23
            ? hours.contains { $0.kind == .downpour }
            : named == .downpour || (day.precipSumMM ?? 0) >= downpourDayMM || hours.contains { $0.kind == .downpour }
        return pours ? [.downpour: day.precipProb] : [:]
    }

    // heatWords are the strip words for a run of hot days, strongest first, so a
    // week of furnaces reads with variety instead of one repeated adjective.
    private static let heatWords = ["Scorcher", "Brutal", "Baking", "Sweltering", "Roaster", "Sizzler"]

    // varyLabels breaks up runs of the same character so a hot week does not
    // read as a single word repeated. Days sharing a category are ranked by
    // intensity and given distinct words from that category's pool, strongest
    // first. A lone day of a category keeps its canonical word.
    private static func varyLabels(_ plans: [DayPlan]) -> [DayPlan] {
        var result = plans
        assignPool(&result, categories: ["Scorcher", "Hot"], words: heatWords) {
            $0.day.apparentHighC ?? $0.day.highC
        }
        return result
    }

    // assignPool spreads a word pool across the days whose category is in the set,
    // ordered by intensity so the strongest day takes the first word. It leaves a
    // single such day untouched, since one word does not repeat.
    private static func assignPool(
        _ plans: inout [DayPlan], categories: Set<String>, words: [String],
        intensity: (DayPlan) -> Double
    ) {
        let indices = plans.indices.filter { categories.contains(plans[$0].category) }
        guard indices.count > 1 else { return }
        let ranked = indices.sorted { intensity(plans[$0]) > intensity(plans[$1]) }
        for (rank, index) in ranked.enumerated() {
            plans[index].label = words[min(rank, words.count - 1)]
        }
    }

    // isKinder orders days from the worst to be out in to the best, with a day to stay
    // in below any other.
    static func isKinder(_ a: DayPlan, _ b: DayPlan) -> Bool {
        a.staysIn == b.staysIn ? a.score < b.score : a.staysIn
    }

    // read is the week in one plain line: the day to bank on and the day to dodge,
    // in the skua's voice. Nil when there are too few days to compare.
    static func read(_ days: [DayPlan]) -> String? {
        guard days.count >= 2 else { return nil }
        guard let best = days.max(by: isKinder),
            let worst = days.min(by: isKinder) else { return nil }
        let bestName = dayName(best.date)
        let worstName = dayName(worst.date)
        let spread = best.score - worst.score
        let worstBad = worst.grade == "Rough" || worst.staysIn || isWet(worst.category)
        let bestGood = best.grade == "Good" && !best.staysIn && best.score >= 55

        if bestGood, worstBad, best.id != worst.id {
            return "\(bestName)'s the one to bank on. \(worstName) \(knock(worst)), so plan around it."
        }
        if worstBad, best.id != worst.id {
            return "\(worstName) \(knock(worst)). Bank the better days around it."
        }
        if bestGood {
            return "\(bestName)'s the pick of the week. The rest are fine, just nothing to write home about."
        }
        if spread < 8 {
            return "A steady stretch out there. No standout, no disaster, same beak every morning."
        }
        return "\(bestName) edges out the week. Not dramatic, but it's your best shot at outside."
    }

    // dayLine is what she says about a whole day of storms, downpours, snow, sleet,
    // ice, or fog, nil for any other hazard. The hours are the day's own, empty past
    // the hourly forecast.
    static func dayLine(hazard: String, rough: Bool, hours: [HourlyPoint]) -> String? {
        switch hazard {
        case "storm":
            guard rough else {
                return Falling.storm.advice
            }
            // Doing things early only helps when the storms come later.
            let first = hours.first { $0.kind == .storm }
            var cal = Calendar.current
            cal.timeZone = PlaceClock.zone
            let late = first.map { cal.component(.hour, from: $0.time) >= 12 } ?? false
            return late
                ? "A stormy one. Do the outside things early or not at all, and go in at the first rumble."
                : "A stormy one. Keep plans loose, and go in at the first rumble."
        case "downpour":
            return rough
                ? "A soaker of a day. Real cover, dry socks, and no hurry."
                : Falling.downpour.advice
        case "ice":
            return rough
                ? "Ice on everything. Stay put if you can. If you can't, leave early and go slow."
                : Falling.ice.advice
        case "heavySnow":
            return rough
                ? "A heavy snow day. Boots, the warm coat, and twice the time to get anywhere."
                : Falling.heavySnow.advice
        case "sleet":
            return rough
                ? "A day of sleet. It stings and it's slick, so cover up and mind your feet."
                : Falling.sleet.advice
        case "snow": return Falling.snow.advice
        case "flurries": return Falling.flurries.advice
        case "fog": return "Foggy for part of it. Take the road slow."
        default: return nil
        }
    }

    // take is the skua's read on a single day, for the day's detail sheet.
    static func take(for dp: DayPlan, hours: [HourlyPoint] = []) -> String {
        let n = dayName(dp.date)
        let hazard = dp.category == "Fog" ? "fog" : dp.hazard
        if let line = dayLine(hazard: hazard, rough: dp.grade == "Rough", hours: hours) { return line }
        switch dp.category {
        case "Rainy": return "Rain's likely. Take a proper jacket and plan around it."
        case "Wet", "Showers": return "\(n) turns wet in patches. Keep a jacket close and your plans loose."
        case "Scorcher": return "\(n) is very hot. Do anything outside at dawn, while it is cool."
        case "Hot": return "\(n) runs hot. Chase shade and drink more than you think you need."
        case "Frozen": return "\(n) freezes hard. Wear warm layers and mind the pipes."
        case "Cold": return "\(n) bites. Real-coat weather, not the fashion one."
        case "Windy": return "\(n) howls. Tuck away anything loose before it blows off."
        case "Cloudy": return "\(n) stays gray, but it holds off. Still a fine day to get out."
        default: return "\(n) behaves. Nothing to dodge, so use it before the week turns."
        }
    }

    // daylight is a day's daytime hours, thinned to keep the detail list short.
    static func daylight(for day: DailyPoint, in forecast: Forecast) -> [HourlyPoint] {
        let hours = daylightRaw(for: day, in: forecast)
        guard hours.count > 7 else { return hours }
        return hours.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
    }

    // allHours is every forecast hour of a day, by the place's clock.
    static func allHours(of day: DailyPoint, in forecast: Forecast) -> [HourlyPoint] {
        var cal = Calendar.current
        cal.timeZone = PlaceClock.zone
        return forecast.hourly.filter { cal.isDate($0.time, inSameDayAs: day.date) }
    }

    // dayName names a day for prose: Tomorrow, then the weekday.
    static func dayName(_ date: Date) -> String {
        if PlaceClock.calendar.isDateInTomorrow(date) { return "Tomorrow" }
        return date.formatted(Date.placeStyle.weekday(.wide))
    }

    // shortDay names a day for a tight row: Tmrw, then the short weekday.
    static func shortDay(_ date: Date) -> String {
        if PlaceClock.calendar.isDateInTomorrow(date) { return "Tmrw" }
        return date.formatted(Date.placeStyle.weekday(.abbreviated))
    }

    // character turns a day's dominant hazard into a punchy word and a color.
    private static func character(
        hazard: String, rough: Bool, stats s: WindowStats, day: DailyPoint
    ) -> (label: String, tint: Color) {
        switch hazard {
        case "storm": return (rough ? "Stormy" : "Storm risk", Theme.rain)
        case "downpour": return (rough ? "Washout" : "Could pour", Theme.rain)
        case "rain": return (rough ? "Rainy" : "Wet", Theme.rain)
        case "heat": return s.feelsMaxC >= 35 ? ("Scorcher", tempColor(day.highC)) : ("Hot", tempColor(day.highC))
        case "cold": return s.tempMinC <= -6 ? ("Frozen", Theme.blue) : ("Cold", Theme.blue)
        case "wind": return ("Windy", Theme.teal)
        case "showers": return ("Showers", Theme.rain)
        case "ice": return ("Icy", Theme.blue)
        case "sleet": return ("Sleet", Theme.blue)
        case "heavySnow": return ("Heavy snow", Theme.blue)
        case "snow": return ("Snowy", Theme.blue)
        case "flurries": return ("Flurries", Theme.blue)
        default:
            let cond = day.condition.lowercased()
            if cond.contains("fog") || cond.contains("mist") { return ("Fog", Theme.slate) }
            if cond.contains("cloud") || cond.contains("overcast") { return ("Cloudy", Theme.slate) }
            // A plain clear day reads calm. Green is saved for the week's pick.
            return ("Clear", Theme.muted)
        }
    }

    // knock names how a bad day misbehaves, for the week read.
    private static func knock(_ dp: DayPlan) -> String {
        switch dp.category {
        case "Washout": return "pours"
        case "Rainy", "Wet", "Showers", "Could pour": return "turns wet"
        case "Stormy", "Storm risk": return "turns stormy"
        case "Heavy snow", "Snowy": return "turns snowy"
        case "Icy", "Sleet": return "turns icy"
        case "Scorcher", "Hot": return "cooks"
        case "Frozen", "Cold": return "bites"
        case "Windy": return "howls"
        default: return "sulks"
        }
    }

    // isWet reports whether a label reads as a wet day.
    private static func isWet(_ category: String) -> Bool {
        ["Washout", "Could pour", "Stormy", "Storm risk", "Rainy", "Wet", "Showers"].contains(category)
    }

    // bestDaylightHour is the most comfortable daytime hour, when the hourly
    // forecast still reaches that day. A Good hour over by sunset comes first. When
    // every hour has a hazard it is the least risky one, or none on a day to stay in.
    private static func bestDaylightHour(
        for day: DailyPoint, in forecast: Forecast
    ) -> (hour: HourlyPoint?, trouble: Trouble?) {
        let hours = daylightRaw(for: day, in: forecast)
        if let trouble = FlightPlan.trouble(in: hours, comfort: hourScore) {
            guard case .risky(_, _, let at) = trouble else { return (nil, trouble) }
            return (hours.first { $0.time == at }, trouble)
        }
        let good = hours.filter { $0.isGood && (day.sunset <= day.sunrise || $0.isOver(by: day.sunset)) }
        let free = good.isEmpty ? hours.filter { !$0.isTrouble } : good
        let safe = free.isEmpty ? hours.filter { $0.hazard == nil } : free
        return (safe.max(by: { hourScore($0) < hourScore($1) }), nil)
    }

    // hourScore rates a single hour for being outside, reusing the window scorer.
    private static func hourScore(_ h: HourlyPoint) -> Double {
        guard let s = windowStats([h]) else { return 0 }
        return statsScore(s)
    }

    // daylightRaw is a day's daytime hours, from sunrise to sunset when known,
    // else the whole calendar day.
    private static func daylightRaw(for day: DailyPoint, in forecast: Forecast) -> [HourlyPoint] {
        if day.sunset > day.sunrise, day.sunrise.timeIntervalSince1970 > 0 {
            return forecast.hourly.filter { $0.time >= day.sunrise && $0.time <= day.sunset }
        }
        let end = day.date.addingTimeInterval(86400)
        return forecast.hourly.filter { $0.time >= day.date && $0.time < end }
    }
}

// WeekAhead extends the flight plan past today: a one-line week read in the bird's
// voice, then a tappable arc per upcoming day. It self-hides with too few days.
struct WeekAhead: View {
    let forecast: Forecast
    @State private var selected: DayPlan?
    @Environment(\.cardFills) private var fills
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let days = FlightWeek.plans(for: forecast)
        if days.count >= 2, let read = FlightWeek.read(days) {
            let bestID = days.max(by: FlightWeek.isKinder)?.id
            VStack(alignment: .leading, spacing: 12) {
                Rectangle().fill(Theme.hair).frame(height: 1).padding(.vertical, 4)
                Text("THE WEEK AHEAD")
                    .typeFont(size: 11, relativeTo: .caption, weight: .semibold).kerning(1.2)
                    .foregroundStyle(Theme.muted)
                Text(read)
                    .typeFont(size: 16, relativeTo: .callout, weight: .regular, design: .serif)
                    .foregroundStyle(Theme.text)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if fills {
                    // The days share the width evenly: one row when they fit,
                    // else two rows of equal tiles.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            dayButtons(days, bestID: bestID, minWidth: 84)
                        }
                        LazyVGrid(columns: evenColumns((days.count + 1) / 2), spacing: 8) {
                            dayButtons(days, bestID: bestID)
                        }
                    }
                } else {
                    // The columns widen with the words, so the grid drops from
                    // three to two to one by itself.
                    let narrowest = grownSize(96, relativeTo: .caption, at: textSize)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: narrowest), spacing: 8)], spacing: 8) {
                        dayButtons(days, bestID: bestID)
                    }
                }
            }
            .padding(.top, 6)
            .onAppear { if shotSheet == "day" { selected = days.first } }
            .sheet(item: $selected) { dp in DayPlanSheet(day: dp, forecast: forecast).holdsAlerts() }
        }
    }

    // dayButtons is one tappable tile per day, each at least minWidth wide.
    private func dayButtons(_ days: [DayPlan], bestID: Date?, minWidth: CGFloat? = nil) -> some View {
        ForEach(days) { dp in
            Button {
                selected = dp
                Haptics.tick()
            } label: {
                dayTile(dp, isBest: dp.id == bestID)
                    .frame(minWidth: minWidth)
            }
            .buttonStyle(.plain)
        }
    }

    // evenColumns is count grid columns of equal width.
    private func evenColumns(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: max(1, count))
    }

    // shortLabels are the words for a tile too narrow for the usual ones.
    private static let shortLabels = ["Heavy snow": "Snowy", "Storm risk": "Storms", "Could pour": "Wet"]

    // dayTile is one tappable day: its name and its character. The sky, rain,
    // and temperatures live in the 7-day card, so they are not repeated here.
    private func dayTile(_ dp: DayPlan, isBest: Bool) -> some View {
        let showBest = isBest && dp.grade == "Good" && !dp.staysIn
        let label = showBest ? "Best" : dp.label
        let tint = showBest ? Theme.green : dp.tint
        let across = FlightLayout(textSize) == .across
        return VStack(alignment: .leading, spacing: 4) {
            Text(FlightWeek.shortDay(dp.date))
                .typeFont(size: 14, relativeTo: .footnote, weight: .semibold)
                .foregroundStyle(Theme.text)
            ViewThatFits(in: .horizontal) {
                Text(label.uppercased())
                Text((Self.shortLabels[label] ?? label).uppercased())
                    .minimumScaleFactor(across ? 0.8 : 1)
                    .fixedSize(horizontal: false, vertical: !across)
            }
            .typeFont(size: 11, relativeTo: .caption, weight: .bold).kerning(0.5)
            .foregroundStyle(tint)
            .lineLimit(across ? 1 : nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(tint.opacity(0.25), lineWidth: 1))
        .contentShape(Rectangle())
    }
}

// DayPlanSheet is the detail behind a tapped day: the bird's read, the day's best
// window to be out, its stats, the shape of its daylight, and a reminder.
struct DayPlanSheet: View {
    let day: DayPlan
    let forecast: Forecast
    @Environment(\.dismiss) private var dismiss
    @State private var reminded = false

    private var hours: [HourlyPoint] { FlightWeek.daylight(for: day.day, in: forecast) }
    // read is her line for the day, from every hour it has.
    private var read: String { FlightWeek.take(for: day, hours: FlightWeek.allHours(of: day.day, in: forecast)) }
    private var when: String {
        "\(day.date.formatted(Date.placeStyle.weekday(.wide).month(.abbreviated).day())) · High \(f(day.day.highC))° · Low \(f(day.day.lowC))°"
    }

    var body: some View {
        MomentDetailScaffold(dismiss: dismiss) {
            DetailHeader(
                icon: conditionSymbol(day.day.condition, night: false), tint: day.tint,
                title: FlightWeek.dayName(day.date), when: when)
            BirdRead(text: read)
            DayStatsRow(day: day.day)
            if let best = day.best { WindowPick(point: best, trouble: day.trouble) }
            if !hours.isEmpty { HourWindow(hours: hours, daily: forecast.daily) }
            if let best = day.best, best.time > Date() {
                RemindButton(
                    at: best.time, title: "\(FlightWeek.dayName(day.date)): \(day.trouble == nil ? "best window" : "least risky hour")",
                    message: read, reminded: $reminded)
            }
        }
    }
}

// DayStatsRow shows a day's headline numbers: the odds of rain or snow, peak UV, and top wind.
struct DayStatsRow: View {
    let day: DailyPoint
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = FlightLayout(textSize) == .stacked
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            let falls = HourKind(condition: day.condition, precipMM: 0)?.word ?? "rain"
            stat(
                icon: falls == "rain" ? "umbrella.fill" : fallsIcon(falls), tint: Theme.rain,
                value: "\(day.precipProb)%", unit: falls)
            stat(icon: "sun.max.fill", tint: Theme.amber, value: "\(Int(day.uvIndexMax.rounded()))", unit: "UV")
            if let w = day.windMaxKph {
                stat(icon: "wind", tint: Theme.teal, value: "\(mph(w))", unit: unitSpeed())
            }
        }
        .fixedSize(horizontal: false, vertical: FlightLayout(textSize) != .across)
    }

    // stat is one labeled figure in the row.
    private func stat(icon: String, tint: Color, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).typeFont(size: 14, relativeTo: .footnote).foregroundStyle(tint)
            Text(value).typeFont(size: 17, relativeTo: .body, weight: .semibold, design: .serif).foregroundStyle(Theme.text)
            unitText(unit).typeFont(size: 11, relativeTo: .caption).foregroundStyle(Theme.muted)
        }
        // The symbols differ in height, which shows once they grow, so the
        // boxes match the tallest.
        .frame(
            maxWidth: .infinity, maxHeight: FlightLayout(textSize) == .across ? nil : .infinity, alignment: .topLeading)
        .padding(12)
        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// WindowPick calls out the day's best hour to be outside.
struct WindowPick: View {
    let point: HourlyPoint
    // trouble is set when the hour is only the least risky one.
    var trouble: Trouble?
    private var tint: Color { trouble?.tint ?? Theme.green }
    private var line: String {
        trouble?.line ?? "Around \(point.time.placeHour), \(f(point.tempC))° and \(point.condition.lowercased())."
    }

    var body: some View {
        MarkedWords {
            Image(systemName: trouble?.hazard.falling.icon ?? "figure.walk").typeFont(size: 15, relativeTo: .callout).foregroundStyle(tint)
        } words: {
            VStack(alignment: .leading, spacing: 2) {
                Text(trouble?.label ?? "Best window").typeFont(size: 11, relativeTo: .caption, weight: .semibold).kerning(0.5).foregroundStyle(Theme.muted)
                Text(line)
                    .typeFont(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background { TintedTile(tint: tint) }
    }
}
