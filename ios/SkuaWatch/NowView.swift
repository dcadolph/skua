import Charts
import SwiftUI

// NowPage is the watch app's first screen: the temperature, the sky, the day's
// high and low, Bonxie dressed for the hour, the worst official warning, the
// next-hour rain sentence when rain is near, the air quality the iPhone sent,
// and how old the data is. When a warning or a failed check leaves it short of
// height it gives things up by Cut, and never the temperature or the warning.
struct NowPage: View {
    // fc is the forecast on screen.
    let fc: Forecast
    // place is the forecast place's name, empty when unknown.
    let place: String
    // warnings are the official warnings, standing and checked or not.
    @ObservedObject var warnings: WatchWarnings
    // again is the check the page's foot runs when it is tapped.
    let again: CheckAgain

    var body: some View {
        Group {
            if warnings.standing.isEmpty, !warnings.unchecked {
                page(.nothing)
            } else {
                ViewThatFits(in: .vertical) {
                    page(.nothing)
                    page(.bonxie)
                    page(.air)
                    page(.size)
                    page(.rain)
                    page(.age)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle(place.isEmpty ? "Skua" : place)
        .containerBackground(Theme.rain.opacity(0.18).gradient, for: .tabView)
    }

    // Cut is how much the page gives up to fit, each step on top of the last.
    private enum Cut: Int {
        case nothing
        // bonxie drops the picture.
        case bonxie
        // air drops the air quality.
        case air
        // size draws the temperature smaller.
        case size
        // rain drops the rain line, which has its own page while rain is near.
        case rain
        // age drops the age of the data.
        case age
    }

    // page lays the screen out with everything up to cut given up.
    private func page(_ cut: Cut) -> some View {
        func keeps(_ step: Cut) -> Bool { cut.rawValue < step.rawValue }
        let c = fc.current
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(f(c.tempC))°")
                        .font(.system(size: keeps(.size) ? 50 : 36, weight: .light, design: .rounded))
                        .foregroundStyle(tempColor(c.tempC))
                        .minimumScaleFactor(0.7)
                    Label(c.condition, systemImage: conditionSymbol(c.condition, night: !c.isDay))
                        .font(.footnote)
                        .symbolRenderingMode(.multicolor)
                        .lineLimit(1)
                    if let today = fc.daily.first {
                        Text("H \(f(today.highC))°  L \(f(today.lowC))°")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 0)
                if keeps(.bonxie), let art = BonxieArt.asset(for: c) {
                    Image(art)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .accessibilityLabel("Bonxie dressed for the weather")
                }
            }
            // The foot's tap area can reach up this far, and the warning wins.
            WarningLine(warnings: warnings).zIndex(1)
            if keeps(.rain), let rain = rainLine {
                Label(rain, systemImage: "umbrella.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.rain)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if keeps(.air) { AirLine(fc: fc, now: Date()) }
            CheckLine(fc: fc, unchecked: warnings.unchecked, aged: keeps(.age), again: again)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // rainLine is the next-hour sentence, shown only when the nowcast has rain
    // falling or starting.
    private var rainLine: String? {
        switch Nowcast.outlook(fc) {
        case .starts, .falling: return Nowcast.sentence(fc)
        case .dry, .unknown: return nil
        }
    }
}

// NoWeatherPage stands in until there is a forecast: a wait, or word that none
// came. A warning never waits for the weather, so it leads here too.
struct NoWeatherPage: View {
    // failed reports that the forecast did not come.
    let failed: Bool
    // warnings are the official warnings, standing and checked or not.
    @ObservedObject var warnings: WatchWarnings
    // retry asks for the forecast and the warnings again.
    let retry: () -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            page(cloud: true)
            page(cloud: false)
            // The largest text on the smallest watch needs more than the screen.
            ScrollView { page(cloud: false) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // page lays the screen out, with the cloud when there is room.
    private func page(cloud: Bool) -> some View {
        VStack(spacing: 8) {
            WarningLine(warnings: warnings)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            if failed {
                if cloud {
                    Image(systemName: "cloud.slash")
                        .font(.title2)
                        .foregroundStyle(Theme.muted)
                }
                Text("No weather yet.")
                if warnings.unchecked { UncheckedLine() }
                Button("Try again", action: retry)
            } else {
                ProgressView().fixedSize()
                if warnings.unchecked { UncheckedLine() }
            }
            Spacer(minLength: 0)
        }
    }
}

// AirLine shows the air quality index in its band's color when the iPhone
// has sent a reading that still holds.
struct AirLine: View {
    // fc is the forecast that carries the reading.
    let fc: Forecast
    // now is the moment read.
    let now: Date

    var body: some View {
        if let air = AirReads.air(fc, at: now) {
            Label("AQI \(air.usAqi)", systemImage: "aqi.medium")
                .foregroundStyle(airColor(air.usAqi))
                .font(.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

// AgeLine tells when the data was observed, turning amber once it is older
// than half an hour.
struct AgeLine: View {
    // fc is the forecast whose age is shown.
    let fc: Forecast
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            Text(Self.words(fc, now: ctx.date))
                .font(.caption2)
                .foregroundStyle(WatchCache.age(fc, now: ctx.date) > WatchCache.staleAfter ? Theme.amber : Theme.muted)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.7)
        }
    }

    // words are the line's text, like "As of 6:45 PM, 12m ago".
    static func words(_ fc: Forecast, now: Date) -> String {
        let age = WatchCache.age(fc, now: now)
        return "As of \(fc.current.time.placeTime)" + (age >= 60 ? ", \(WatchCache.ageLabel(age)) ago" : "")
    }
}

// RainPage charts the next hour's precipitation minute by minute, under the
// sentence that reads it.
struct RainPage: View {
    // fc is the forecast on screen.
    let fc: Forecast

    var body: some View {
        let points = Nowcast.series(fc)
        let peak = points.map(\.mmPerHour).max() ?? 0
        VStack(alignment: .leading, spacing: 6) {
            Text(Nowcast.sentence(fc) ?? "No nowcast for this place.")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            MinuteChart(points: points, peak: peak, start: points.first?.time ?? Date())
                .frame(maxHeight: .infinity)
            AgeLine(fc: fc)
        }
        .navigationTitle("Next hour")
        .containerBackground(Theme.rain.opacity(0.25).gradient, for: .tabView)
    }
}

// MinuteChart draws the minute series as bars, with the time axis marked in
// minutes from the first point.
struct MinuteChart: View {
    // points is the minute series to draw.
    let points: [NowcastPoint]
    // peak is the highest intensity in the series, in mm/h.
    let peak: Double
    // start is the time the axis counts minutes from.
    let start: Date

    var body: some View {
        Chart(points) { p in
            let m: Double = minute(p)
            RectangleMark(
                xStart: .value("Minute", m),
                xEnd: .value("Next", m + 0.85),
                yStart: .value("Base", 0.0),
                yEnd: .value("mm/h", p.mmPerHour))
                .foregroundStyle(Theme.rain)
        }
        .chartXScale(domain: 0...60)
        .chartYScale(domain: 0...max(peak, 1))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: [0, 15, 30, 45, 60]) { v in
                AxisGridLine().foregroundStyle(Theme.hair)
                AxisValueLabel {
                    if let m = v.as(Double.self) {
                        Text(m == 0 ? "Now" : "\(Int(m))m").font(.caption2)
                    }
                }
            }
        }
    }

    // minute is a point's offset from the axis start, in minutes.
    private func minute(_ p: NowcastPoint) -> Double {
        p.time.timeIntervalSince(start) / 60
    }
}
