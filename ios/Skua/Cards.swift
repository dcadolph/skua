import SwiftUI

// DailyCard is the 7 day list with temperature range bars; a tap on any day
// expands its full detail.
struct DailyCard: View {
    let days: [DailyPoint]
    // style picks the row treatment: bars for the range track, compact for text.
    var style: String = "bars"
    @State private var expanded: Set<Date> = []
    @Environment(\.cardFills) private var fills
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        GlassSection(title: "7-day", icon: "calendar", tint: Theme.accent) {
            let weekLow = days.map(\.lowC).min() ?? 0
            let weekHigh = days.map(\.highC).max() ?? 1
            let span = max(1, weekHigh - weekLow)
            VStack(spacing: 0) {
                ForEach(days) { d in
                    dayRow(d, weekLow: weekLow, span: span)
                    if expanded.contains(d.date) {
                        dayDetail(d)
                    }
                }
            }
        }
    }

    // dayRow is one tappable summary line. In a card that fills its cell the
    // rows share any spare height between them.
    private func dayRow(_ d: DailyPoint, weekLow: Double, span: Double) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                if expanded.contains(d.date) {
                    expanded.remove(d.date)
                } else {
                    expanded.insert(d.date)
                }
            }
            Haptics.tick()
        } label: {
            if textSize.isAccessibilitySize {
                largeRow(d)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
            } else {
                row(d, weekLow: weekLow, span: span)
                    .padding(.vertical, 7)
                    .frame(maxHeight: fills ? .infinity : nil)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
    }

    // row is a day on one line. Above the default text size it leaves out a
    // range bar too narrow to read, and moves a condition that does not fit to
    // a second line. Where the columns alone are too wide, it is a large row.
    @ViewBuilder
    private func row(_ d: DailyPoint, weekLow: Double, span: Double) -> some View {
        if TextLayout(textSize) == .across {
            HStack(spacing: 10) {
                columns(d)
                if style == "compact" {
                    condition(d).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    bar(d, weekLow: weekLow, span: span)
                }
                high(d)
            }
        } else if style == "compact" {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    columns(d)
                    condition(d)
                    Spacer(minLength: 0)
                    high(d)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 10) {
                        columns(d)
                        Spacer(minLength: 0)
                        high(d)
                    }
                    // The words wrap, so their length does not count toward the fit.
                    condition(d).fixedSize(horizontal: false, vertical: true)
                        .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
                largeRow(d)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    columns(d)
                    bar(d, weekLow: weekLow, span: span).frame(minWidth: 60)
                    high(d)
                }
                spreadRow(d)
                largeRow(d)
            }
        }
    }

    // spreadRow is a day's columns spread over the width, with nothing between
    // the low and the high.
    private func spreadRow(_ d: DailyPoint) -> some View {
        HStack(spacing: 0) {
            day(d)
            Spacer(minLength: 4)
            sky(d)
            Spacer(minLength: 4)
            chance(d)
            Spacer(minLength: 4)
            low(d)
            Spacer(minLength: 4)
            high(d)
        }
    }

    // columns is the day, its sky, its chance of rain or snow, and its low.
    @ViewBuilder
    private func columns(_ d: DailyPoint) -> some View {
        day(d)
        sky(d)
        chance(d)
        low(d)
    }

    // day names the day.
    private func day(_ d: DailyPoint) -> some View {
        Text(d.date.formatted(Date.placeStyle.weekday(.abbreviated)))
            .typeFont(.subheadline, weight: .semibold)
            .foregroundStyle(Theme.text)
            .dayColumn(.day, alignment: .leading)
    }

    // sky is the day's symbol.
    private func sky(_ d: DailyPoint) -> some View {
        Image(systemName: conditionSymbol(d.condition, night: false))
            .typeFont(size: 14, relativeTo: .footnote)
            .foregroundStyle(tempColor(d.highC))
            .dayColumn(.sky, alignment: .center)
    }

    // chance is the day's chance of rain or snow.
    private func chance(_ d: DailyPoint) -> some View {
        Text("\(d.precipProb)%")
            .typeFont(.caption)
            .foregroundStyle(d.precipProb >= 30 ? Theme.rain : Theme.muted)
            .dayColumn(.chance, alignment: .trailing)
    }

    // low is the day's low. It keeps to one line, and a figure a point too wide
    // for its column runs into the gap before it.
    private func low(_ d: DailyPoint) -> some View {
        Text("\(f(d.lowC))°")
            .typeFont(.subheadline, weight: .semibold)
            .fixedSize()
            .foregroundStyle(tempColor(d.lowC))
            .dayColumn(.low, alignment: .trailing)
    }

    // high is the day's high.
    private func high(_ d: DailyPoint) -> some View {
        Text("\(f(d.highC))°")
            .typeFont(.subheadline, weight: .semibold)
            .foregroundStyle(tempColor(d.highC))
            .dayColumn(.high, alignment: .trailing)
    }

    // condition is the day's weather in words.
    private func condition(_ d: DailyPoint) -> some View {
        Text(d.condition)
            .typeFont(.caption)
            .foregroundStyle(Theme.muted)
    }

    // bar is the day's range set in the week's.
    private func bar(_ d: DailyPoint, weekLow: Double, span: Double) -> some View {
        GeometryReader { geo in
            let x = (d.lowC - weekLow) / span * geo.size.width
            let w = max(8, (d.highC - d.lowC) / span * geo.size.width)
            Capsule()
                .fill(Theme.hair)
                .frame(height: 5)
                .frame(maxHeight: .infinity, alignment: .center)
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [tempColor(d.lowC), tempColor(d.highC)],
                        startPoint: .leading, endPoint: .trailing)
                )
                .frame(width: w, height: 5)
                .offset(x: x)
                .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 20)
    }

    // largeRow is a day at the accessibility text sizes, and at smaller ones on a
    // screen too narrow for the columns: the day and its sky, then its low, high,
    // and chance, with no range bar.
    private func largeRow(_ d: DailyPoint) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Text(d.date.formatted(Date.placeStyle.weekday(.abbreviated))).foregroundStyle(Theme.text)
                Image(systemName: conditionSymbol(d.condition, night: false)).foregroundStyle(tempColor(d.highC))
            }
            let low = Text("\(f(d.lowC))°").foregroundStyle(tempColor(d.lowC))
            let high = Text("\(f(d.highC))°").foregroundStyle(tempColor(d.highC))
            let chance = Text("\(d.precipProb)%").foregroundStyle(d.precipProb >= 30 ? Theme.rain : Theme.muted)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    low
                    high
                    chance
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 14) {
                        low
                        high
                    }
                    chance
                }
            }
        }
        .typeFont(.subheadline, weight: .semibold)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // dayDetail is the expanded readout for one day.
    private func dayDetail(_ d: DailyPoint) -> some View {
        StatGrid(columns: 3, spacing: 12) {
            if let hi = d.apparentHighC, let lo = d.apparentLowC {
                Stat(label: "Feels", value: tempRange(f(lo), f(hi)), icon: "thermometer.medium", tint: Theme.accent)
            }
            if let sum = d.precipSumMM {
                Stat(label: "Rain total", value: rainText(sum), icon: "drop.fill", tint: Theme.rain)
            }
            Stat(label: "UV max", value: String(format: "%.0f", d.uvIndexMax), icon: "sun.max.fill", tint: Theme.yellow)
            if let wind = d.windMaxKph {
                Stat(label: "Wind max", value: "\(mph(wind)) \(unitSpeed())", icon: "wind", tint: Theme.green)
            }
            if let gust = d.windGustMaxKph {
                Stat(label: "Gusts", value: "\(mph(gust)) \(unitSpeed())", icon: "wind.circle.fill", tint: Theme.teal)
            }
            if let daylight = d.daylightSec {
                Stat(label: "Daylight", value: String(format: "%.1f h", daylight / 3600), icon: "sun.horizon.fill", tint: Theme.accent)
            }
            Stat(label: "Sunrise", value: d.sunrise.placeTime, icon: "sunrise.fill", tint: Theme.accent)
            Stat(label: "Sunset", value: d.sunset.placeTime, icon: "sunset.fill", tint: Theme.accent)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .background(Theme.hair.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

// DayColumn is one lined up column of the 7-day card.
enum DayColumn: CaseIterable {
    case day, sky, chance, low, high

    // width is the column's width at the default text size.
    var width: CGFloat {
        switch self {
        case .day: 40
        case .sky: 22
        case .chance, .high: 34
        case .low: 32
        }
    }

    // style is the text style of what the column holds, which its width follows.
    var style: Font.TextStyle {
        switch self {
        case .day, .low, .high: .subheadline
        case .sky: .footnote
        case .chance: .caption
        }
    }

    // width(at:) is the column's width at a text size. Above the default size
    // it adds a little room, since bold figures widen faster than their style.
    func width(at textSize: DynamicTypeSize) -> CGFloat {
        let spare: CGFloat = TextLayout(textSize) == .across ? 0 : 4
        return grownSize(width + spare, relativeTo: style, at: textSize)
    }
}

// DayColumnFrame sets a view in its column of the 7-day card.
private struct DayColumnFrame: ViewModifier {
    // column is the column the view belongs to.
    let column: DayColumn
    // alignment places the view in the column.
    let alignment: Alignment
    @Environment(\.typeScale) private var scale
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        content.frame(width: column.width(at: textSize) * scale, alignment: alignment)
    }
}

extension View {
    // dayColumn sets a view in its column of the 7-day card.
    fileprivate func dayColumn(_ column: DayColumn, alignment: Alignment) -> some View {
        modifier(DayColumnFrame(column: column, alignment: alignment))
    }
}

// DetailsCard is the stat grid with sunrise and sunset.
struct DetailsCard: View {
    let current: Current
    let today: DailyPoint?
    @Environment(\.cardFills) private var fills

    var body: some View {
        GlassSection(title: "Details grid", icon: "square.grid.2x2.fill", tint: Theme.muted) {
            if fills {
                // The rows share the height of the card between them.
                Grid(horizontalSpacing: 8, verticalSpacing: 14) {
                    ForEach(Array(stride(from: 0, to: stats.count, by: 2)), id: \.self) { i in
                        GridRow {
                            stat(i)
                            if i + 1 < stats.count {
                                stat(i + 1)
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
            } else {
                StatGrid(columns: 2, spacing: 14) {
                    ForEach(stats.indices, id: \.self) { i in
                        stat(i)
                    }
                }
            }
        }
    }

    // stats is each label and value, in reading order.
    private var stats: [(label: String, value: String)] {
        var all = [
            ("UV index", String(format: "%.1f", current.uvIndex)),
            ("Dew point", "\(f(current.dewPointC))°"),
            ("Wind gust", "\(mph(current.windGustKph)) \(unitSpeed())"),
            ("Pressure", pressureText(current.pressureHPa)),
            ("Visibility", distanceText(current.visibilityKm)),
            ("Cloud cover", "\(current.cloudCover)%"),
        ]
        if let today {
            all.append(("Sunrise", today.sunrise.placeTime))
            all.append(("Sunset", today.sunset.placeTime))
        }
        return all
    }

    // stat is the labeled value at index i.
    private func stat(_ i: Int) -> some View {
        Stat(label: stats[i].label, value: stats[i].value)
    }
}

// Stat is one labeled value, with an optional tinted icon chip that gives the
// number a color identity.
struct Stat: View {
    let label: String
    let value: String
    var icon: String? = nil
    var tint: Color = Theme.muted
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = TextLayout(textSize)
        let square = grownSize(24, relativeTo: .caption, at: textSize)
        HStack(spacing: 8) {
            if let icon {
                Image(systemName: icon)
                    .typeFont(size: 11, relativeTo: .caption, weight: .semibold)
                    .foregroundStyle(tint)
                    .frame(width: square, height: square)
                    .background(tint.opacity(0.22), in: RoundedRectangle(cornerRadius: 7))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(label.uppercased())
                    .typeFont(size: 9.5, relativeTo: .caption, weight: .medium)
                    .kerning(0.5)
                    .foregroundStyle(Theme.muted)
                unitText(value)
                    .typeFont(.subheadline, weight: .semibold)
                    .foregroundStyle(Theme.text)
                    .lineLimit(layout == .across ? 1 : nil)
                    .minimumScaleFactor(layout == .across ? 0.7 : 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// AirCard is the air quality readout.
struct AirCard: View {
    let air: AirQuality

    var body: some View {
        GlassSection(title: "Air quality", icon: "aqi.medium", tint: Theme.green) {
            SideRow(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(air.usAqi)")
                    .typeFont(size: 40, relativeTo: .title3, weight: .semibold, design: .serif)
                    .foregroundStyle(airColor(air.usAqi))
                VStack(alignment: .leading, spacing: 0) {
                    Text(air.category).typeFont(.headline).foregroundStyle(Theme.text)
                    Text("US AQI").typeFont(.caption).foregroundStyle(Theme.muted)
                }
            }
            StatLine(columns: 2, spacing: 18) {
                Stat(label: "PM2.5", value: String(format: "%.1f", air.pm25))
                Stat(label: "PM10", value: String(format: "%.0f", air.pm10))
                Stat(label: "Ozone", value: String(format: "%.0f", air.ozone))
                Stat(label: "NO2", value: String(format: "%.0f", air.no2))
            }
        }
    }
}

// UVCard is the ultraviolet readout: the index, its category, and sun advice.
struct UVCard: View {
    let uv: Double
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let across = TextLayout(textSize) == .across
        return GlassSection(title: "UV index", icon: "sun.max.trianglebadge.exclamationmark.fill", tint: Theme.amber) {
            SideRow(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(Int(uv.rounded()))")
                    .typeFont(size: 40, relativeTo: .title3, weight: .semibold, design: .serif)
                    .foregroundStyle(MetricReader.uvColor(uv))
                VStack(alignment: .leading, spacing: 0) {
                    Text(uvCategory(uv)).typeFont(.headline).foregroundStyle(Theme.text)
                    Text("Peak today").typeFont(.caption).foregroundStyle(Theme.muted)
                }
                if across {
                    Spacer(minLength: 8)
                    Text(uvAdvice(uv))
                        .typeFont(.caption).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 150, alignment: .trailing)
                }
            }
            if !across {
                Text(uvAdvice(uv))
                    .typeFont(.caption).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // uvCategory bands the index by the WHO scale.
    private func uvCategory(_ uv: Double) -> String {
        switch uv {
        case ..<3: return "Low"
        case ..<6: return "Moderate"
        case ..<8: return "High"
        case ..<11: return "Very high"
        default: return "Extreme"
        }
    }

    // uvAdvice gives the sun-protection guidance for the index.
    private func uvAdvice(_ uv: Double) -> String {
        switch uv {
        case ..<3: return "No protection needed."
        case ..<6: return "Hat and sunscreen if out a while."
        case ..<8: return "Sunscreen, hat, shade at midday."
        case ..<11: return "Cover up, SPF 30 plus, skip midday sun."
        default: return "Full cover and shade. Limit sun."
        }
    }
}

// AuroraCard is the northern-lights readout: the planetary Kp index, a level
// word, and whether the aurora is likely visible from here.
struct AuroraCard: View {
    let aurora: Aurora
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let across = TextLayout(textSize) == .across
        return GlassSection(title: "Aurora", icon: "sparkles", tint: Theme.purple) {
            SideRow(alignment: .firstTextBaseline, spacing: 12) {
                Text(String(format: "%.0f", aurora.kp))
                    .typeFont(size: 40, relativeTo: .title3, weight: .semibold, design: .serif)
                    .foregroundStyle(Theme.purple)
                VStack(alignment: .leading, spacing: 0) {
                    Text(aurora.level).typeFont(.headline).foregroundStyle(Theme.text)
                    Text("Kp index").typeFont(.caption).foregroundStyle(Theme.muted)
                }
                if across {
                    Spacer(minLength: 8)
                    sight
                }
            }
            if !across { sight }
        }
    }

    // sight says whether the lights can be seen from here.
    private var sight: some View {
        Label(aurora.visible ? "Visible tonight" : "Not visible here",
              systemImage: aurora.visible ? "eye.fill" : "eye.slash")
            .typeFont(.caption, weight: .semibold)
            .foregroundStyle(aurora.visible ? Theme.green : Theme.muted)
    }
}

// WindCard shows the current wind speed and gusts with a compass pointing the way
// the wind is blowing.
struct WindCard: View {
    let current: Current
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // dial is the compass's width, which grows with its letter and arrow.
        let dial = grownSize(68, relativeTo: .title3, at: textSize)
        return GlassSection(title: "Wind", icon: "wind", tint: Theme.teal) {
            SideRow(spacing: 20) {
                ZStack {
                    Circle().stroke(Theme.muted.opacity(0.3), lineWidth: 2)
                    Text("N").typeFont(size: 9, relativeTo: .caption, weight: .bold).foregroundStyle(Theme.muted)
                        .offset(y: -28 * dial / 68)
                    Image(systemName: "arrow.up")
                        .typeFont(size: 22, relativeTo: .title3, weight: .bold)
                        .foregroundStyle(Theme.teal)
                        .rotationEffect(.degrees(Double(current.windDirDeg) + 180))
                }
                .frame(width: dial, height: dial)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(mph(current.windKph))")
                            .typeFont(size: 30, relativeTo: .title3, weight: .semibold, design: .serif)
                            .foregroundStyle(Theme.text)
                        unitText(unitSpeed()).typeFont(.caption).foregroundStyle(Theme.muted)
                    }
                    Text("From the \(cardinal(current.windDirDeg))").typeFont(.subheadline).foregroundStyle(Theme.muted)
                    unitText("Gusts \(mph(current.windGustKph)) \(unitSpeed())").typeFont(.caption).foregroundStyle(Theme.muted)
                }
                if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
            }
        }
    }

    // cardinal names the compass direction a bearing points from.
    private func cardinal(_ deg: Int) -> String {
        let names = ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]
        return names[Int((Double(deg) + 22.5) / 45) % 8]
    }
}

// ComfortCard reads humidity and dew point as a plain verdict on how the air
// feels, rather than repeating the raw gauges.
struct ComfortCard: View {
    let current: Current
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        GlassSection(title: "Comfort", icon: "humidity.fill", tint: Theme.cyan) {
            SideRow(alignment: .firstTextBaseline, spacing: 12) {
                // The largest style grows the least, which keeps "Comfortable" on one line.
                Text(verdict(current.dewPointC))
                    .typeFont(size: 26, relativeTo: .largeTitle, weight: .semibold, design: .serif)
                    .foregroundStyle(Theme.text)
                if !textSize.isAccessibilitySize { Spacer(minLength: 8) }
                VStack(alignment: textSize.isAccessibilitySize ? .leading : .trailing, spacing: 0) {
                    Text("\(current.humidity)%").typeFont(.headline).foregroundStyle(Theme.text)
                    Text("Humidity").typeFont(.caption).foregroundStyle(Theme.muted)
                }
            }
            Text(note(current.dewPointC)).typeFont(.caption).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // verdict bands the dew point into a one-word read of the air.
    private func verdict(_ dewC: Double) -> String {
        switch dewC * 1.8 + 32 {
        case ..<50: return "Dry"
        case ..<60: return "Comfortable"
        case ..<65: return "Sticky"
        case ..<70: return "Muggy"
        default: return "Oppressive"
        }
    }

    // note explains the verdict in a sentence.
    private func note(_ dewC: Double) -> String {
        switch dewC * 1.8 + 32 {
        case ..<50: return "The air is dry. Easy to be out in, and it will feel cooler than the number."
        case ..<60: return "The air sits easy today. No stick, no strain."
        case ..<65: return "A little sticky. You will notice it working outside."
        case ..<70: return "Muggy. The air holds water, so it feels warmer than it reads."
        default: return "Oppressive. Heavy, wet air. Slow down and keep water close."
        }
    }
}

// MarineCard shows the coastal sea state: wave height, swell, and period. It is
// only built when the marine read is available, which is near a coast.
struct MarineCard: View {
    let marine: Marine

    var body: some View {
        GlassSection(title: "Sea state", icon: "water.waves", tint: Theme.cyan) {
            StatLine(columns: 3, spacing: 18) {
                Stat(label: "Waves", value: height(marine.waveHeightM), icon: "water.waves", tint: Theme.cyan)
                Stat(label: "Swell", value: height(marine.swellHeightM), icon: "water.waves.and.arrow.down", tint: Theme.teal)
                Stat(label: "Period", value: "\(Int(marine.wavePeriodS.rounded())) s", icon: "timer", tint: Theme.muted)
            }
        }
    }

    // height renders a meter value in feet or meters to match the unit setting.
    private func height(_ meters: Double) -> String {
        if imperialUnits() {
            return String(format: "%.0f ft", meters * 3.28084)
        }
        return String(format: "%.1f m", meters)
    }
}

// ChangesCard shows how today's forecast moved since yesterday's. It only
// appears when something moved enough to matter.
struct ChangesCard: View {
    let changes: [ForecastChange]

    var body: some View {
        GlassSection(title: "Since yesterday's forecast", icon: "arrow.triangle.2.circlepath", tint: Theme.accent) {
            ForEach(changes, id: \.self) { c in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label(c))
                            .typeFont(.subheadline)
                            .foregroundStyle(Theme.text)
                        Text("Was \(value(c.was, kind: c.kind))")
                            .typeFont(.caption)
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Text(value(c.now, kind: c.kind))
                        .typeFont(.headline)
                        .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    // label names a change for its row.
    private func label(_ c: ForecastChange) -> String {
        switch c.kind {
        case "rainArrival": return "Rain due"
        case "rainChance": return "Rain chance"
        default: return "Today's high"
        }
    }

    // value formats one side of a change in the chosen units.
    private func value(_ v: Double, kind: String) -> String {
        switch kind {
        case "rainArrival":
            return Date(timeIntervalSince1970: v).placeTime
        case "rainChance":
            return "\(Int(v.rounded()))%"
        default:
            return "\(f(v))°"
        }
    }
}

// FactCard is the bird's daily note from history: what happened on this date.
struct FactCard: View {
    let fact: Fact

    var body: some View {
        GlassSection(title: "On this day", icon: "book.fill", tint: Theme.violet) {
            Text(fact.text)
                .typeFont(.subheadline)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if fact.year > 0 {
                Text(String(fact.year))
                    .typeFont(.caption, weight: .semibold)
                    .foregroundStyle(Theme.accent)
            }
        }
    }
}

// AlertsSection is the alerts card, when there is anything on it, with a line
// under it after a check for warnings that failed.
struct AlertsSection: View {
    // alerts are the standing warnings.
    let alerts: [WeatherAlert]
    // unchecked reports that the last check failed.
    let unchecked: Bool

    var body: some View {
        if !alerts.isEmpty {
            AlertsCard(alerts: alerts)
        }
        if unchecked {
            Text("Couldn't check for warnings.")
                .typeFont(size: 12, relativeTo: .footnote)
                .foregroundStyle(Theme.pageMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// AlertsCard lists active severe weather alerts.
struct AlertsCard: View {
    let alerts: [WeatherAlert]

    var body: some View {
        GlassSection(title: "Alerts", icon: "exclamationmark.triangle.fill", tint: Theme.warn) {
            ForEach(alerts) { a in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 8) {
                        if !a.description.isEmpty {
                            Text(a.description).typeFont(.footnote).foregroundStyle(Theme.muted)
                        }
                        if !a.instruction.isEmpty {
                            Text(a.instruction).typeFont(.footnote, weight: .semibold).foregroundStyle(Theme.text)
                        }
                    }
                    .padding(.top, 6)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.event)
                            .typeFont(.headline)
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(severityColor(a.severity))
                        Text(a.area)
                            .typeFont(.caption)
                            .foregroundStyle(Theme.muted)
                    }
                }
                .tint(Theme.muted)
            }
        }
    }
}

// Chip is a small outlined metadata pill.
struct Chip: View {
    let text: String
    var body: some View {
        Text(text)
            .typeFont(.footnote)
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
    }
}
