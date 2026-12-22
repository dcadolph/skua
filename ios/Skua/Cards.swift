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
    @Environment(\.typeScale) private var scale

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
            } else {
            HStack(spacing: 10) {
                        Text(d.date.formatted(Date.placeStyle.weekday(.abbreviated)))
                            .typeFont(.subheadline, weight: .semibold)
                            .foregroundStyle(Theme.text)
                            .frame(width: 40 * scale, alignment: .leading)
                        Image(systemName: conditionSymbol(d.condition, night: false))
                            .typeFont(size: 14)
                            .foregroundStyle(tempColor(d.highC))
                            .frame(width: 22 * scale)
                        Text("\(d.precipProb)%")
                            .typeFont(.caption)
                            .foregroundStyle(d.precipProb >= 30 ? Theme.rain : Theme.muted)
                            .frame(width: 34 * scale, alignment: .trailing)
                        Text("\(f(d.lowC))°")
                            .typeFont(.subheadline, weight: .semibold)
                            .foregroundStyle(tempColor(d.lowC))
                            .frame(width: 32 * scale, alignment: .trailing)
                        if style == "compact" {
                            Text(d.condition)
                                .typeFont(.caption)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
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
                Text("\(f(d.highC))°")
                    .typeFont(.subheadline, weight: .semibold)
                    .foregroundStyle(tempColor(d.highC))
                    .frame(width: 34 * scale, alignment: .trailing)
            }
            .padding(.vertical, 7)
            .frame(maxHeight: fills ? .infinity : nil)
            .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
    }

    // largeRow is a day at the accessibility text sizes: the day and its chance, then
    // its low and high, with no range bar.
    private func largeRow(_ d: DailyPoint) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Text(d.date.formatted(Date.placeStyle.weekday(.abbreviated))).foregroundStyle(Theme.text)
                Image(systemName: conditionSymbol(d.condition, night: false)).foregroundStyle(tempColor(d.highC))
            }
            HStack(spacing: 14) {
                Text("\(f(d.lowC))°").foregroundStyle(tempColor(d.lowC))
                Text("\(f(d.highC))°").foregroundStyle(tempColor(d.highC))
                Text("\(d.precipProb)%").foregroundStyle(d.precipProb >= 30 ? Theme.rain : Theme.muted)
            }
        }
        .typeFont(.subheadline, weight: .semibold)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }

    // dayDetail is the expanded readout for one day.
    private func dayDetail(_ d: DailyPoint) -> some View {
        StatGrid(columns: 3, spacing: 12) {
            if let hi = d.apparentHighC, let lo = d.apparentLowC {
                Stat(label: "Feels", value: "\(f(lo))° to \(f(hi))°", icon: "thermometer.medium", tint: Theme.accent)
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

    var body: some View {
        HStack(spacing: 8) {
            if let icon {
                Image(systemName: icon)
                    .typeFont(size: 11, weight: .semibold)
                    .foregroundStyle(tint)
                    .frame(width: 24, height: 24)
                    .background(tint.opacity(0.22), in: RoundedRectangle(cornerRadius: 7))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(label.uppercased())
                    .typeFont(size: 9.5, weight: .medium)
                    .kerning(0.5)
                    .foregroundStyle(Theme.muted)
                unitText(value)
                    .typeFont(.subheadline, weight: .semibold)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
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
                    .typeFont(size: 40, weight: .semibold, design: .serif)
                    .foregroundStyle(airColor(air.usAqi))
                VStack(alignment: .leading, spacing: 0) {
                    Text(air.category).typeFont(.headline).foregroundStyle(Theme.text)
                    Text("US AQI").typeFont(.caption).foregroundStyle(Theme.muted)
                }
            }
            SideRow(spacing: 18) {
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

    var body: some View {
        GlassSection(title: "UV index", icon: "sun.max.trianglebadge.exclamationmark.fill", tint: Theme.amber) {
            SideRow(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(Int(uv.rounded()))")
                    .typeFont(size: 40, weight: .semibold, design: .serif)
                    .foregroundStyle(MetricReader.uvColor(uv))
                VStack(alignment: .leading, spacing: 0) {
                    Text(uvCategory(uv)).typeFont(.headline).foregroundStyle(Theme.text)
                    Text("Peak today").typeFont(.caption).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 8)
                Text(uvAdvice(uv))
                    .typeFont(.caption).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 150, alignment: .trailing)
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

    var body: some View {
        GlassSection(title: "Aurora", icon: "sparkles", tint: Theme.purple) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(String(format: "%.0f", aurora.kp))
                    .typeFont(size: 40, weight: .semibold, design: .serif)
                    .foregroundStyle(Theme.purple)
                VStack(alignment: .leading, spacing: 0) {
                    Text(aurora.level).typeFont(.headline).foregroundStyle(Theme.text)
                    Text("Kp index").typeFont(.caption).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 8)
                Label(aurora.visible ? "Visible tonight" : "Not visible here",
                      systemImage: aurora.visible ? "eye.fill" : "eye.slash")
                    .typeFont(.caption, weight: .semibold)
                    .foregroundStyle(aurora.visible ? Theme.green : Theme.muted)
            }
        }
    }
}

// WindCard shows the current wind speed and gusts with a compass pointing the way
// the wind is blowing.
struct WindCard: View {
    let current: Current

    var body: some View {
        GlassSection(title: "Wind", icon: "wind", tint: Theme.teal) {
            HStack(spacing: 20) {
                ZStack {
                    Circle().stroke(Theme.muted.opacity(0.3), lineWidth: 2)
                    Text("N").typeFont(size: 9, weight: .bold).foregroundStyle(Theme.muted).offset(y: -28)
                    Image(systemName: "arrow.up")
                        .typeFont(size: 22, weight: .bold)
                        .foregroundStyle(Theme.teal)
                        .rotationEffect(.degrees(Double(current.windDirDeg) + 180))
                }
                .frame(width: 68, height: 68)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(mph(current.windKph))")
                            .typeFont(size: 30, weight: .semibold, design: .serif)
                            .foregroundStyle(Theme.text)
                        unitText(unitSpeed()).typeFont(.caption).foregroundStyle(Theme.muted)
                    }
                    Text("From the \(cardinal(current.windDirDeg))").typeFont(.subheadline).foregroundStyle(Theme.muted)
                    unitText("Gusts \(mph(current.windGustKph)) \(unitSpeed())").typeFont(.caption).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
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

    var body: some View {
        GlassSection(title: "Comfort", icon: "humidity.fill", tint: Theme.cyan) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verdict(current.dewPointC))
                    .typeFont(size: 26, weight: .semibold, design: .serif)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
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
            HStack(spacing: 18) {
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

    // severityColor maps NWS severity to the shared color language.
    private func severityColor(_ s: String) -> Color {
        switch s {
        case "Extreme", "Severe": return Theme.warn
        case "Moderate": return Theme.amber
        default: return Theme.muted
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
