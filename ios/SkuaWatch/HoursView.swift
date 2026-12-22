import Charts
import SwiftUI

// HoursPage shows the next 24 hours. The Digital Crown moves the selected hour
// along the temperature line, and Bonxie's picture follows it.
struct HoursPage: View {
    // fc is the forecast on screen.
    let fc: Forecast
    // crown is the Digital Crown's position, one step per hour.
    @State private var crown = WatchStore.startHour

    var body: some View {
        let hours = Array(fc.hourly.filter { $0.time.addingTimeInterval(3600) > Date() }.prefix(24))
        if hours.isEmpty {
            Text("No hourly forecast.")
                .foregroundStyle(Theme.muted)
                .navigationTitle("Hours")
        } else {
            let idx = min(max(0, Int(crown.rounded())), hours.count - 1)
            let h = hours[idx]
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(idx == 0 ? "This hour" : h.time.placeHour)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                        Text("\(f(h.tempC))°")
                            .font(.system(size: 34, weight: .light, design: .rounded))
                            .foregroundStyle(tempColor(h.tempC))
                        Label(h.condition, systemImage: conditionSymbol(h.condition, night: isNight(h.time, daily: fc.daily)))
                            .font(.caption2)
                            .symbolRenderingMode(.multicolor)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if let art = BonxieArt.asset(for: h, daily: fc.daily) {
                        Image(art)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .accessibilityLabel("Bonxie dressed for this hour")
                    }
                }
                HStack(spacing: 10) {
                    Label("\(h.precipProb)%", systemImage: "drop.fill")
                        .foregroundStyle(Theme.rain)
                    Label("\(mph(h.windKph)) \(unitSpeed())", systemImage: "wind")
                        .accessibilityLabel(spokenUnits("Wind \(mph(h.windKph)) \(unitSpeed())"))
                        .foregroundStyle(Theme.teal)
                    if let uv = h.uvIndex {
                        Label("\(Int(uv.rounded()))", systemImage: "sun.max.fill")
                            .foregroundStyle(Theme.yellow)
                    }
                }
                .font(.caption2)
                .labelStyle(CompactLabel())
                HourLine(hours: hours, selected: h.time)
                    .frame(maxHeight: .infinity)
            }
            .focusable()
            .digitalCrownRotation(
                $crown, from: 0, through: Double(hours.count - 1), by: 1, sensitivity: .low,
                isContinuous: false, isHapticFeedbackEnabled: true)
            .navigationTitle("Hours")
            .containerBackground(Theme.accent.opacity(0.16).gradient, for: .tabView)
        }
    }
}

// HourLine draws the temperature through the hours with the selected hour
// marked.
struct HourLine: View {
    // hours are the hours to draw.
    let hours: [HourlyPoint]
    // selected is the time of the marked hour.
    let selected: Date

    var body: some View {
        let temps = hours.map { Double(f($0.tempC)) }
        let lo = (temps.min() ?? 0) - 2
        let hi = (temps.max() ?? 0) + 2
        Chart {
            ForEach(hours) { h in
                AreaMark(x: .value("Hour", h.time), yStart: .value("Base", lo), yEnd: .value("Temp", Double(f(h.tempC))))
                    .foregroundStyle(Theme.accent.opacity(0.18).gradient)
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Hour", h.time), y: .value("Temp", Double(f(h.tempC))))
                    .foregroundStyle(Theme.accent)
                    .interpolationMethod(.monotone)
            }
            RuleMark(x: .value("Selected", selected))
                .foregroundStyle(Theme.text.opacity(0.7))
            if let s = hours.first(where: { $0.time == selected }) {
                PointMark(x: .value("Hour", s.time), y: .value("Temp", Double(f(s.tempC))))
                    .foregroundStyle(Theme.text)
                    .symbolSize(30)
            }
        }
        .chartYScale(domain: lo...hi)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { v in
                AxisValueLabel {
                    if let d = v.as(Date.self) {
                        Text(d.formatted(Date.placeStyle.hour())).font(.caption2)
                    }
                }
            }
        }
    }
}

// CompactLabel puts a label's icon tight against its title.
struct CompactLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon
            configuration.title
        }
    }
}
