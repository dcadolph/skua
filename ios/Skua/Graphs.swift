import Charts
import SwiftUI

// GraphSeries defines one graphable hourly data series.
struct GraphSeries: Identifiable {
    // id is the stable series key.
    let id: String
    // label names the series in the picker and header.
    let label: String
    // unit is the display unit shown in the header and readout.
    let unit: String
    // color draws the series.
    let color: Color
    // bar renders bars instead of a line, right for probabilities.
    let bar: Bool
    // value extracts the display value from an hour, nil when the backend did
    // not send the series.
    let value: (HourlyPoint) -> Double?
}

// graphSeriesList is the catalog of series the graph can show, with unit
// labels following the chosen measurement system.
func graphSeriesList() -> [GraphSeries] { [
    GraphSeries(id: "temp", label: "Temperature", unit: unitTemp(), color: Theme.accent, bar: false) { Double(f($0.tempC)) },
    GraphSeries(id: "feels", label: "Feels like", unit: unitTemp(), color: Theme.amber, bar: false) {
        $0.apparentTempC.map { Double(f($0)) }
    },
    GraphSeries(id: "rain", label: "Rain chance", unit: "%", color: Theme.rain, bar: true) { Double($0.precipProb) },
    GraphSeries(id: "wind", label: "Wind", unit: unitSpeed(), color: Theme.green, bar: false) {
        Double(mph($0.windKph))
    },
    GraphSeries(id: "gusts", label: "Gusts", unit: unitSpeed(), color: Theme.teal, bar: false) {
        $0.windGustKph.map { Double(mph($0)) }
    },
    GraphSeries(id: "humidity", label: "Humidity", unit: "%", color: Theme.blue, bar: false) {
        $0.humidity.map(Double.init)
    },
    GraphSeries(id: "dew", label: "Dew point", unit: unitTemp(), color: Theme.cyan, bar: false) {
        $0.dewPointC.map { Double(f($0)) }
    },
    GraphSeries(id: "pressure", label: "Pressure", unit: unitPressure(), color: Theme.purple, bar: false) {
        $0.pressureHPa.map { imperialUnits() ? ($0 * 0.02953 * 100).rounded() / 100 : $0.rounded() }
    },
    GraphSeries(id: "cloud", label: "Cloud cover", unit: "%", color: Theme.slate, bar: false) {
        $0.cloudCover.map(Double.init)
    },
    GraphSeries(id: "uv", label: "UV index", unit: "", color: Theme.yellow, bar: false) { $0.uvIndex },
] }

// GraphCard graphs any hourly series across the next 48 hours. Hold and drag
// on the phone, or point on the Mac, to read an hour; the header reads out the
// exact hour and value, so nothing floats over the plot.
struct GraphCard: View {
    // placeCalendar steps the hour ticks on the shown place's clock.
    private static var placeCalendar: Calendar {
        var cal = Calendar.current
        cal.timeZone = PlaceClock.zone
        return cal
    }

    let hours: [HourlyPoint]
    let seriesID: String
    // window is how many hours ahead to plot.
    var window: Int = 24
    // onSeriesChange persists a chip selection back to the layout instance.
    let onSeriesChange: (String) -> Void
    // onWindowChange persists the chosen horizon back to the layout instance.
    var onWindowChange: (Int) -> Void = { _ in }
    @Environment(\.dynamicTypeSize) private var textSize
    // selected is the hour under the finger or pointer.
    @State private var selected: Date?
    @Environment(\.cardFills) private var fills

    // windowOptions are the horizons the graph offers.
    private let windowOptions = [2, 3, 4, 5, 8, 10, 12, 24]

    private var series: GraphSeries {
        graphSeriesList().first { $0.id == seriesID } ?? graphSeriesList()[0]
    }

    // points pairs each hour in the chosen window with the selected series value.
    // The phone scrolls through every hour, and the Mac shows only the window.
    private var points: [(time: Date, value: Double)] {
        #if os(macOS)
        let shown = hours.prefix(window + 1)
        #else
        let shown = hours[...]
        #endif
        return shown.compactMap { h in
            series.value(h).map { (h.time, $0) }
        }
    }

    // picked is the plotted point nearest the selected hour.
    private var picked: (time: Date, value: Double)? {
        guard let selected else { return nil }
        return points.min {
            abs($0.time.timeIntervalSince(selected)) < abs($1.time.timeIntervalSince(selected))
        }
    }

    // hint tells the reader how to read an exact value on this device.
    private var hint: String {
        #if os(macOS)
        "Point at the chart to read exact values."
        #else
        "Hold and drag the chart to read exact values."
        #endif
    }

    var body: some View {
        GlassSection(title: "Graphs", icon: "chart.xyaxis.line", tint: Theme.accent) {
            seriesHeader
            #if os(macOS)
            // The Mac has room to show every series at once, wrapped.
            FlowLayout(spacing: 6) { seriesChips }
            #else
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { seriesChips }
            }
            #endif
            if points.count > 1 {
                // The plot's own labels stop growing where they would be cut at its edge.
                chart.dynamicTypeSize(...DynamicTypeSize.xLarge)
                Text(hint)
                    .typeFont(.caption2)
                    .foregroundStyle(Theme.muted.opacity(0.8))
            } else {
                Text("This series is not available from the current source.")
                    .typeFont(.footnote)
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    // seriesChips are the buttons that pick the plotted series.
    private var seriesChips: some View {
        ForEach(graphSeriesList()) { s in
            Button {
                onSeriesChange(s.id)
                Haptics.tick()
            } label: {
                Text(s.label)
                    .typeFont(size: 12, relativeTo: .footnote, weight: .semibold)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        seriesID == s.id
                            ? AnyShapeStyle(s.color.opacity(0.9)) : AnyShapeStyle(.ultraThinMaterial),
                        in: Capsule())
                    .foregroundStyle(seriesID == s.id ? Color.black : Theme.muted)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // seriesHeader names what is on screen and hosts the live readout in a
    // fixed slot, so scrubbing never overlays the plot.
    private var seriesHeader: some View {
        SideRow(alignment: .firstTextBaseline, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(series.color)
                    .frame(width: 8, height: 8)
                Text(series.label)
                    .typeFont(.headline)
                    .foregroundStyle(series.color)
            }
            unitText(series.unit)
                .typeFont(.caption)
                .foregroundStyle(Theme.muted)
            Spacer()
            if let picked {
                unitText("\(picked.time.formatted(Date.placeStyle.weekday(.abbreviated).hour()))  \(readout(picked.value))")
                    .typeFont(.footnote, weight: .bold)
                    .foregroundStyle(series.color)
                    .contentTransition(.numericText())
            } else {
                Menu {
                    ForEach(windowOptions, id: \.self) { w in
                        Button("Next \(w) hours") {
                            onWindowChange(w)
                            Haptics.tick()
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("Next \(window)h")
                        Image(systemName: "chevron.down").typeFont(size: 9, relativeTo: .caption, weight: .semibold)
                    }
                    .typeFont(.footnote)
                    .foregroundStyle(Theme.muted)
                }
            }
        }
        .frame(height: TextLayout(textSize) == .across ? 22 : nil)
    }

    // chart draws the selected series with values on the curve and a scrub rule.
    private var chart: some View {
        Chart {
            if let picked {
                RuleMark(x: .value("Hour", picked.time))
                    .foregroundStyle(series.color.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                PointMark(x: .value("Hour", picked.time), y: .value(series.label, picked.value))
                    .foregroundStyle(series.color)
                    .symbolSize(70)
            }
            ForEach(points.indices, id: \.self) { i in
                let p = points[i]
                if series.bar {
                    BarMark(x: .value("Hour", p.time), y: .value(series.label, p.value))
                        .foregroundStyle(series.color.opacity(0.8))
                } else {
                    AreaMark(
                        x: .value("Hour", p.time), yStart: .value("Base", yDomain.lowerBound),
                        yEnd: .value(series.label, p.value))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [series.color.opacity(0.25), series.color.opacity(0)],
                                startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Hour", p.time), y: .value(series.label, p.value))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(series.color)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    if points.count <= 8 || i % 6 == 2 {
                        PointMark(x: .value("Hour", p.time), y: .value(series.label, p.value))
                            .symbolSize(0)
                            .annotation(position: .top, spacing: 3) {
                                Text(axisText(p.value))
                                    .typeFont(size: 10, weight: .bold)
                                    .foregroundStyle(series.color)
                            }
                    }
                }
            }
        }
        .chartYScale(domain: yDomain)
        .chartXSelection(value: $selected)
        .onChange(of: picked?.time) { _, t in
            if t != nil { Haptics.tick() }
        }
        #if !os(macOS)
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: Double(max(2, window)) * 3600)
        #endif
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: window <= 6 ? 1 : (window <= 12 ? 3 : 12),
                                      calendar: Self.placeCalendar)) { _ in
                AxisGridLine().foregroundStyle(Theme.hair)
                AxisValueLabel(format: window <= 12 ? Date.placeStyle.hour() : Date.placeStyle.weekday(.abbreviated).hour())
                    .foregroundStyle(Theme.muted)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.hair)
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(axisText(v))
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .cardHeight(160, fills: fills)
        .animation(.snappy(duration: 0.25), value: seriesID)
    }

    // readout formats a scrubbed value with the series unit.
    private func readout(_ v: Double) -> String {
        if series.id == "pressure", imperialUnits() {
            return String(format: "%.2f %@", v, series.unit)
        }
        if series.unit.isEmpty {
            return "\(Int(v.rounded()))"
        }
        if series.unit == unitTemp() {
            return "\(Int(v.rounded()))°"
        }
        if series.unit == "%" {
            return "\(Int(v.rounded()))%"
        }
        return "\(Int(v.rounded())) \(series.unit)"
    }

    // axisText compactly labels axis ticks and on-curve values.
    private func axisText(_ v: Double) -> String {
        switch series.id {
        case "pressure":
            return imperialUnits() ? String(format: "%.2f", v) : "\(Int(v.rounded()))"
        case "temp", "feels", "dew":
            return "\(Int(v.rounded()))°"
        case "rain", "humidity", "cloud":
            return "\(Int(v.rounded()))%"
        default:
            return "\(Int(v.rounded()))"
        }
    }

    // yDomain pads the series range, with extra headroom for the on-curve
    // value labels; probability series pin to the full scale.
    private var yDomain: ClosedRange<Double> {
        if series.bar || series.id == "humidity" || series.id == "cloud" {
            return 0...112
        }
        let values = points.map(\.value)
        let lo = values.min() ?? 0
        let hi = values.max() ?? 1
        let pad = max(2, (hi - lo) * 0.2)
        return (lo - pad * 0.6)...(hi + pad * 1.6)
    }
}

// NowcastBars is what the Nowcast chart draws for a run of 15-minute points: the
// amounts in the chosen units, the scale that holds them, and the words above.
struct NowcastBars {
    // points is the rain ahead, each point's time the start of its span.
    let points: [MinutelyPoint]
    // imperial picks inches over millimeters.
    var imperial = imperialUnits()

    // barShare is the part of a point's span its bar covers, leaving a gap.
    static let barShare = 0.7
    // leastTopMM is the least depth the scale reaches, so a trickle reads as a
    // trickle and never fills the chart.
    static let leastTopMM = 0.5
    // headroom is how far the scale runs past its top amount, as a multiple, so
    // the top label is whole.
    static let headroom = 1.3
    // leastBar is the share of the scale the smallest bar takes, about 2 points
    // of the shortest chart.
    static let leastBar = 0.05
    // labelRoom is the share of the chart a time label needs to its right.
    static let labelRoom = 0.22

    // unit is the label for the amounts.
    var unit: String { imperial ? "in per 15 min" : "mm per 15 min" }

    // words is how far ahead the points reach.
    var words: String {
        let minutes = Int((Double(points.count) * Nowcast.bucket / 60).rounded())
        if minutes == 60 { return "Next hour" }
        return minutes % 60 == 0 ? "Next \(minutes / 60) hours" : "Next \(minutes) min"
    }

    // wet is the points that get a bar.
    var wet: [MinutelyPoint] { points.filter { $0.precipMM > 0 } }

    // times runs from the first point to the end of the last one's span.
    var times: ClosedRange<Date> {
        let start = points.first?.time ?? .distantPast
        return start...(points.last?.time ?? start).addingTimeInterval(Nowcast.bucket)
    }

    // amount is a depth in the chosen units.
    func amount(_ mm: Double) -> Double { imperial ? mm * 0.0393701 : mm }

    // scale is the amounts the chart covers, with room above the tallest bar.
    var scale: ClosedRange<Double> {
        0...amount(max(points.map(\.precipMM).max() ?? 0, Self.leastTopMM)) * Self.headroom
    }

    // height is how far up the scale a point's bar reaches.
    func height(_ p: MinutelyPoint) -> Double {
        max(amount(p.precipMM), scale.upperBound * Self.leastBar)
    }

    // end is when a point's bar stops.
    func end(_ p: MinutelyPoint) -> Date { p.time.addingTimeInterval(Nowcast.bucket * Self.barShare) }

    // spoken is a point's amount for VoiceOver.
    func spoken(_ p: MinutelyPoint) -> String {
        if imperial, amount(p.precipMM) < 0.005 { return "under 0.01 in" }
        if !imperial, p.precipMM < 0.05 { return "under 0.1 mm" }
        return rainText(p.precipMM, imperial: imperial)
    }

    // ticks is the times to label on the place's clock: quarter hours up to an
    // hour ahead and half hours past it, leaving out one too near the end for
    // its label to fit.
    func ticks(zone: TimeZone = PlaceClock.zone) -> [Date] {
        let length = times.upperBound.timeIntervalSince(times.lowerBound)
        let step: TimeInterval = length > 3600 ? 1800 : 900
        let shift = TimeInterval(zone.secondsFromGMT(for: times.lowerBound))
        let first = ((times.lowerBound.timeIntervalSince1970 + shift) / step).rounded(.up) * step - shift
        let last = times.upperBound.timeIntervalSince1970 - length * Self.labelRoom
        return stride(from: first, through: last, by: step).map(Date.init(timeIntervalSince1970:))
    }
}

// NowcastCard is the next hour or two of fine-grained rain, shown only when rain
// is actually in play.
struct NowcastCard: View {
    let minutely: [MinutelyPoint]
    @Environment(\.cardFills) private var fills

    var body: some View {
        let bars = NowcastBars(points: minutely)
        if !bars.wet.isEmpty {
            GlassSection(title: "Nowcast", icon: "umbrella.fill", tint: Theme.rain) {
                heading(bars)
                Chart(bars.wet, id: \.time) { p in
                    RectangleMark(
                        xStart: .value("Start", p.time), xEnd: .value("End", bars.end(p)),
                        yStart: .value("Dry", 0), yEnd: .value("Rain", bars.height(p)))
                    .foregroundStyle(Theme.rain.opacity(0.85))
                    .accessibilityLabel(p.time.formatted(Date.placeStyle.hour().minute()))
                    .accessibilityValue(bars.spoken(p))
                }
                .chartXScale(domain: bars.times)
                .chartYScale(domain: bars.scale)
                .chartXAxis {
                    AxisMarks(values: bars.ticks()) { _ in
                        AxisGridLine().foregroundStyle(Theme.hair)
                        AxisValueLabel(format: Date.placeStyle.hour().minute())
                            .foregroundStyle(Theme.muted)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 2)) { _ in
                        AxisValueLabel().foregroundStyle(Theme.muted)
                    }
                }
                .cardHeight(80, fills: fills)
                // The time labels stop growing where they would run together.
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
        }
    }

    // heading names the chart, its unit, and its reach on one line, or on two or
    // three when they do not fit.
    private func heading(_ bars: NowcastBars) -> some View {
        let name = HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(Theme.rain).frame(width: 8, height: 8)
            Text("Rain intensity")
                .typeFont(.headline)
                .foregroundStyle(Theme.rain)
        }
        let unit = Text(bars.unit).typeFont(.caption).foregroundStyle(Theme.muted)
        let reach = Text(bars.words).typeFont(.footnote).foregroundStyle(Theme.muted)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                name
                unit
                Spacer(minLength: 0)
                reach
            }
            VStack(alignment: .leading, spacing: 2) {
                name
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    unit
                    Spacer(minLength: 0)
                    reach
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                name
                unit
                reach
            }
        }
    }
}
