import Charts
import SwiftUI
import WidgetKit

// SkuaEntry is one moment of a complication: the forecast it reads and the
// time it shows. Each view reads the forecast at the entry's date, so future
// entries stay right between refreshes.
struct SkuaEntry: TimelineEntry {
    // date is when the entry shows.
    let date: Date
    // stored is the cached forecast, nil when none has been fetched yet.
    let stored: WatchCache.Stored?

    // fc is the forecast, nil when none has been fetched yet.
    var fc: Forecast? { stored?.forecast }
}

// RectLayout is how a rectangular complication lays out its metrics.
enum RectLayout: String, CaseIterable, Codable, Sendable {
    // big shows one value large, with its detail and gauge.
    case big
    // chart shows one value over a small chart of the coming hours.
    case chart
    // trio shows three values side by side.
    case trio
}

// staleNote is the data's age, like "45m old", once it passes half an hour,
// nil while it is fresh.
func staleNote(_ fc: Forecast, at date: Date) -> String? {
    let age = WatchCache.age(fc, now: date)
    return age > WatchCache.staleAfter ? "\(WatchCache.ageLabel(age)) old" : nil
}

// NoData is what a complication shows before the first forecast lands, or
// when the forecast lacks the metric.
struct NoData: View {
    // family is the complication's shape.
    let family: WidgetFamily
    // what names the missing value for the shapes with room to say it.
    var what = "No forecast yet. Open Skua."
    // hasPlace is false when Skua has nowhere to look yet.
    var hasPlace = WatchCache.hasPlace || WatchCache.load() != nil

    var body: some View {
        switch family {
        case .accessoryInline where !hasPlace: Text("Open Skua")
        case .accessoryRectangular where !hasPlace: Text("Open Skua to choose a place").font(.footnote)
        case .accessoryCorner where !hasPlace: Text("Skua").widgetLabel { Text("Open Skua") }
        case _ where !hasPlace:
            ZStack {
                AccessoryWidgetBackground()
                Text("Open Skua").font(.system(size: 11, weight: .semibold)).multilineTextAlignment(.center)
            }
        case .accessoryInline: Text("Skua: \(what.lowercased())")
        case .accessoryRectangular: Text(what).font(.footnote)
        case .accessoryCorner: Text("--").widgetLabel { Text("Skua") }
        default: ZStack { AccessoryWidgetBackground(); Text("--") }
        }
    }
}

// AgeTag is the small stale-data note in a rectangular complication.
struct AgeTag: View {
    // note is the age text, nil hides the tag.
    let note: String?
    // slot is the slot drawn in.
    let slot: Slot

    var body: some View {
        if let note {
            Label(note, systemImage: "clock")
                .font(.caption2)
                .foregroundStyle(slot.paint(Theme.amber))
        }
    }
}

// MetricView draws any metric in any family: the custom complication and
// most ready-made ones. Each family has its own design: a gauge or dial in
// the circle, the value with a curved gauge or line in the corner, one line
// inline, and the chosen layout in the rectangle.
struct MetricView: View {
    // entry is the moment drawn.
    let entry: SkuaEntry
    // metrics are the values shown: the first alone, all three in a trio.
    let metrics: [WeatherMetric]
    // layout is the rectangular layout.
    var layout: RectLayout = .big
    // title replaces the metric's title in the rectangle's header.
    var title: String? = nil

    var body: some View {
        SlotReader { slot in
            if let fc = entry.fc, let first = metrics.first {
                if let r = MetricReader.read(first, fc, at: entry.date) {
                    if let spoken = r.spoken, layout != .trio {
                        draw(r, fc: fc, slot: slot)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(spoken)
                    } else {
                        draw(r, fc: fc, slot: slot)
                    }
                } else if layout == .trio && slot.family == .accessoryRectangular {
                    trio(fc, slot: slot)
                } else {
                    NoData(family: slot.family, what: "No data for \(first.title.lowercased())")
                }
            } else {
                NoData(family: slot.family)
            }
        }
    }

    // draw lays out one reading in the slot's family.
    @ViewBuilder
    private func draw(_ r: MetricReading, fc: Forecast, slot: Slot) -> some View {
        let stale = staleNote(fc, at: entry.date)
        switch slot.family {
        case .accessoryCircular:
            CircularMetric(r: r, slot: slot)
        case .accessoryCorner:
            CornerSlotView(slot: slot, label: cornerLabel(r, stale: stale)) {
                cornerCenter(r, slot: slot, stale: stale != nil)
            }
        case .accessoryRectangular:
            switch layout {
            case .big: BigMetric(r: r, slot: slot, stale: stale, title: title)
            case .chart:
                if let pts = MetricReader.series(r.metric, fc, from: entry.date) {
                    ChartMetric(r: r, points: pts, start: entry.date, slot: slot, stale: stale, title: title)
                } else {
                    BigMetric(r: r, slot: slot, stale: stale, title: title)
                }
            case .trio: trio(fc, slot: slot)
            }
        default:
            Label {
                ViewThatFits {
                    Text(r.inline + (stale.map { ", \($0)" } ?? ""))
                    if let short = r.inlineShort {
                        Text(short + (stale.map { ", \($0)" } ?? ""))
                    }
                    if let stale {
                        Text("\(stale): \(r.inlineShort ?? r.inline)")
                    }
                }
            } icon: {
                Image(systemName: r.symbol)
            }
        }
    }

    // trio lays three metrics side by side, a dash where the forecast has
    // none.
    private func trio(_ fc: Forecast, slot: Slot) -> some View {
        let picks = Array((metrics + [.rainChance, .wind, .humidity]).prefix(3))
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(Array(picks.enumerated()), id: \.offset) { _, m in
                    let r = MetricReader.read(m, fc, at: entry.date)
                    VStack(spacing: 1) {
                        Image(systemName: r?.symbol ?? m.symbol)
                            .font(.system(size: 13))
                            .foregroundStyle(slot.paint(r?.tint ?? .white))
                            .accent(slot)
                        Text(r.map(Self.trioValue) ?? "--")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text(r?.unit ?? r?.label ?? m.label)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            AgeTag(note: staleNote(fc, at: entry.date), slot: slot)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // trioValue is a reading's number in a trio cell. The high and low show
    // both, since the cell is labeled "Today", not the temperature now.
    static func trioValue(_ r: MetricReading) -> String {
        r.metric == .highLow ? r.value.replacingOccurrences(of: " ", with: "") : r.short
    }

    // cornerLabel is the gauge when the reading has one and the data is
    // fresh, else the reading's corner text or the data's age.
    private func cornerLabel(_ r: MetricReading, stale: String?) -> CornerLabel {
        if let stale { return .text(stale) }
        if let g = r.gauge, r.metric != .rainNextHour { return .gauge(g) }
        return .text(r.corner)
    }

    // cornerCenter is the corner's content: a symbol for the metrics that
    // read best as one, the short value for the rest. Once the data is old
    // the age takes the label, so the metrics whose label carried the value
    // move it to the middle. The wind's label holds its direction and gusts,
    // so its speed always sits in the middle.
    @ViewBuilder
    private func cornerCenter(_ r: MetricReading, slot: Slot, stale: Bool) -> some View {
        let pictured: Set<WeatherMetric> = stale ? [.condition, .moon] : [.condition, .moon, .rainNextHour, .bestHour, .sun]
        if r.metric == .bonxie {
            if let art = r.art {
                Image(art).art(slot).frame(width: 34, height: 34).clipShape(Circle())
            } else {
                Image(systemName: r.symbol).accent(slot)
            }
        } else if pictured.contains(r.metric) {
            Image(systemName: r.symbol)
                .symbolRenderingMode(slot.accented ? .monochrome : .multicolor)
                .foregroundStyle(slot.paint(r.tint))
                .accent(slot)
        } else {
            Text(stale && r.metric == .highLow ? Self.trioValue(r) : r.short)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
    }
}

// CircularMetric draws a reading in the circle: a gauge where it has a
// scale, a dial for the wind, a picture for the sky, the moon, and Bonxie,
// and the value with its symbol otherwise.
struct CircularMetric: View {
    // r is the reading drawn.
    let r: MetricReading
    // slot is the slot drawn in.
    let slot: Slot

    var body: some View {
        switch r.metric {
        case .wind: windDial
        case .condition, .moon: picture
        case .bonxie: bonxie
        case .rainNextHour: rain
        case .temperature, .feelsLike, .highLow, .sun, .uv, .airQuality:
            if let g = r.gauge { openGauge(g) } else { plain }
        default:
            if let g = r.gauge { ring(g) } else { plain }
        }
    }

    // openGauge is the open ring with end labels, for values on a day's
    // scale or an index: UV and air quality.
    private func openGauge(_ g: MetricGauge) -> some View {
        Gauge(value: g.fraction) {
            if r.metric == .uv || r.metric == .airQuality {
                Text(r.metric == .uv ? "UV" : "AQI")
            } else {
                Image(systemName: r.metric == .sun ? r.symbol : r.metric == .feelsLike ? r.metric.symbol : symbolForTemp)
            }
        } currentValueLabel: {
            ringValue
        } minimumValueLabel: {
            Text(endsFit(g) ? g.low ?? "" : "")
        } maximumValueLabel: {
            Text(endsFit(g) ? g.high ?? "" : "")
        }
        .gaugeStyle(.accessoryCircular)
        .tint(slot.ramp(g.stops))
        .accent(slot)
    }

    // ringValue is the value in a ring's middle, set smaller from four
    // characters, e.g. "-72°" or "126°", so it clears the ring.
    @ViewBuilder
    private var ringValue: some View {
        if r.short.count >= 4 {
            Text(r.short)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.6)
        } else {
            Text(r.short).minimumScaleFactor(0.6)
        }
    }

    // endsFit reports whether the scale's end labels fit side by side under
    // the open ring, e.g. "48" and "62" but not "-47" and "-33". The sun's
    // ends are clock times, which never fit.
    private func endsFit(_ g: MetricGauge) -> Bool {
        r.metric != .sun && (g.low ?? "").count + (g.high ?? "").count <= 5
    }

    // symbolForTemp is the sky symbol a temperature reading carries.
    private var symbolForTemp: String { r.metric == .highLow ? "arrow.up.arrow.down" : r.symbol }

    // ring is the closed ring for percentages.
    private func ring(_ g: MetricGauge) -> some View {
        Gauge(value: g.fraction) {
            Image(systemName: r.symbol)
        } currentValueLabel: {
            ringValue
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(slot.ramp(g.stops))
        .accent(slot)
    }

    // rain is the countdown ring while rain is near, and the umbrella and
    // the word Dry while it is not.
    @ViewBuilder
    private var rain: some View {
        if let g = r.gauge {
            Gauge(value: g.fraction) {
                Image(systemName: "umbrella.fill")
            } currentValueLabel: {
                ringValue
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(slot.ramp([Theme.rain]))
            .accent(slot)
        } else {
            plain
        }
    }

    // plain is the symbol over the value and its unit, on the slot's
    // backdrop.
    private var plain: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -1) {
                Image(systemName: r.symbol)
                    .font(.system(size: 12))
                    .foregroundStyle(slot.paint(r.tint))
                    .accent(slot)
                Text(r.short)
                    .font(.system(size: r.short.count > 4 ? 13 : 16, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                if let unit = r.unit {
                    Text(unit).font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 3)
        }
    }

    // picture is a big symbol with a small value under it.
    private var picture: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: r.symbol)
                    .font(.system(size: 20))
                    .symbolRenderingMode(slot.accented ? .monochrome : .multicolor)
                    .accent(slot)
                Text(r.short)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.6)
            }
        }
    }

    // bonxie is Bonxie's tile in the circle.
    @ViewBuilder
    private var bonxie: some View {
        if let art = r.art {
            Image(art).art(slot).clipShape(Circle())
        } else {
            picture
        }
    }

    // windDial is the speed in the middle with an arrow on the rim pointing
    // where the wind blows.
    private var windDial: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let deg = r.windFrom {
                Image(systemName: "location.north.fill")
                    .font(.system(size: 8))
                    .offset(y: -18)
                    .rotationEffect(.degrees(Double(deg) + 180))
                    .foregroundStyle(slot.paint(Theme.teal))
                    .accent(slot)
            }
            VStack(spacing: -2) {
                Text(r.short)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                Text(r.unit ?? "")
                    .font(.system(size: 9))
            }
        }
    }
}

// BigMetric is the rectangle's one big value: a header, the value, its
// detail, and a line gauge when the reading has a scale.
struct BigMetric: View {
    // r is the reading drawn.
    let r: MetricReading
    // slot is the slot drawn in.
    let slot: Slot
    // stale is the data's age once it is old, nil while fresh.
    let stale: String?
    // title replaces the metric's title in the header.
    var title: String?

    var body: some View {
        HStack(spacing: 6) {
            if r.metric == .bonxie, let art = r.art {
                Image(art).art(slot)
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            VStack(alignment: .leading, spacing: 0) {
                Label(r.heading ?? title ?? (r.metric == .sun ? r.label : r.metric.title), systemImage: r.symbol)
                    .font(.footnote)
                    .lineLimit(1)
                    .foregroundStyle(slot.paint(r.tint))
                    .accent(slot)
                Text(r.value)
                    .font(.system(size: r.value.count > 12 ? 17 : 22, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let stale {
                    AgeTag(note: stale, slot: slot)
                } else {
                    if let g = r.gauge, r.metric != .rainNextHour {
                        Gauge(value: g.fraction) { Text("") }
                            .gaugeStyle(.accessoryLinear)
                            .tint(slot.ramp(g.stops))
                            .accent(slot)
                    }
                    if let d = r.detail {
                        Text(d)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// ChartMetric is the rectangle's value over a chart of the coming hours, or
// of the next hour's minutes for rain.
struct ChartMetric: View {
    // r is the reading drawn.
    let r: MetricReading
    // points are the chart's values.
    let points: [MetricPoint]
    // start is the entry's time, where the chart's now sits.
    let start: Date
    // slot is the slot drawn in.
    let slot: Slot
    // stale is the data's age once it is old, nil while fresh.
    let stale: String?
    // title replaces the metric's title in the header.
    var title: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Label(minutes ? r.value : title ?? r.metric.title, systemImage: r.symbol)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(slot.paint(r.tint))
                    .accent(slot)
                if !minutes {
                    Spacer(minLength: 2)
                    Text(r.value)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                }
            }
            .font(.footnote)
            chart.frame(maxHeight: .infinity)
            AgeTag(note: stale, slot: slot)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // minutes reports a chart over the next hour's minutes.
    private var minutes: Bool { r.metric == .rainNextHour }

    // x is a point's place on the axis: minutes from now for the nowcast,
    // hours from now otherwise.
    private func x(_ p: MetricPoint) -> Double {
        p.time.timeIntervalSince(start) / (minutes ? 60 : 3600)
    }

    // domain is the chart's value scale.
    private var domain: ClosedRange<Double> {
        if let fixed = r.metric.chartRange { return fixed.lowerBound...max(fixed.upperBound, points.map(\.value).max() ?? 0) }
        let lo = points.map(\.value).min() ?? 0
        let hi = points.map(\.value).max() ?? 1
        if minutes { return 0...max(hi, 1) }
        let pad = max((hi - lo) * 0.15, 0.5)
        return (lo - pad)...(hi + pad)
    }

    // chart draws bars for chances, UV, and the nowcast, and a line for the
    // rest, with the hours or minutes marked.
    private var chart: some View {
        let span = minutes ? 60.0 : Double(points.count)
        let style = slot.paint(r.tint)
        return Chart(points) { p in
            if r.metric.barChart {
                RectangleMark(
                    xStart: .value("From", max(0, x(p))), xEnd: .value("To", min(span, x(p) + (minutes ? 0.85 : 0.8))),
                    yStart: .value("Base", domain.lowerBound), yEnd: .value("Value", p.value))
                    .foregroundStyle(style)
            } else {
                AreaMark(x: .value("Hour", x(p) + 0.5), yStart: .value("Base", domain.lowerBound), yEnd: .value("Value", p.value))
                    .foregroundStyle(slot.accented ? AnyShapeStyle(Color.primary.opacity(0.25))
                                     : AnyShapeStyle(LinearGradient(colors: [r.tint.opacity(0.45), r.tint.opacity(0.02)], startPoint: .top, endPoint: .bottom)))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Hour", x(p) + 0.5), y: .value("Value", p.value))
                    .foregroundStyle(style)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.monotone)
            }
        }
        .chartXScale(domain: 0...span, range: .plotDimension(startPadding: 0, endPadding: 3))
        .chartPlotStyle { $0.clipped() }
        .chartYScale(domain: domain)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: minutes ? [0, 30, 60] : [0, span / 2, span]) { v in
                AxisGridLine()
                AxisValueLabel {
                    if let m = v.as(Double.self) { Text(axisLabel(m)).font(.system(size: 9)) }
                }
            }
        }
        .accent(slot)
    }

    // axisLabel names an axis mark: Now, minutes ahead, or the clock hour.
    private func axisLabel(_ m: Double) -> String {
        if m == 0 { return "Now" }
        if minutes { return "\(Int(m))m" }
        return start.addingTimeInterval(m * 3600).placeHour.replacingOccurrences(of: " ", with: "")
    }
}

// NowComplicationView is place and conditions: the temperature and the sky,
// with the day's low to high, and the place's name where there is room.
struct NowComplicationView: View {
    // entry is the moment drawn.
    let entry: SkuaEntry

    var body: some View {
        SlotReader { slot in
            if let fc = entry.fc, let r = MetricReader.read(.temperature, fc, at: entry.date) {
                let m = Moment(fc, at: entry.date)
                let stale = staleNote(fc, at: entry.date)
                switch slot.family {
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 0) {
                        Label(entry.stored?.place.isEmpty == false ? entry.stored!.place : "Skua", systemImage: "location.fill")
                            .font(.footnote)
                            .lineLimit(1)
                            .accent(slot)
                        HStack(spacing: 6) {
                            Image(systemName: m.symbol)
                                .font(.system(size: 26))
                                .symbolRenderingMode(slot.accented ? .monochrome : .multicolor)
                            VStack(alignment: .leading, spacing: -2) {
                                Text(r.value)
                                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                                    .foregroundStyle(slot.paint(r.tint))
                                Text(m.condition).font(.footnote).lineLimit(1)
                            }
                        }
                        if let stale {
                            AgeTag(note: stale, slot: slot)
                        } else if let d = r.detail {
                            Text(d).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                default:
                    MetricView(entry: entry, metrics: [.temperature])
                }
            } else {
                NoData(family: slot.family)
            }
        }
    }
}

// SunView draws the sun's day: an arc from sunrise to sunset with the sun on
// it, and the next sunrise or sunset.
struct SunView: View {
    // entry is the moment drawn.
    let entry: SkuaEntry

    var body: some View {
        SlotReader { slot in
            if let fc = entry.fc, let r = MetricReader.read(.sun, fc, at: entry.date) {
                let day = SunEvent.daylight(fc, at: entry.date)
                let progress = day.map { entry.date.timeIntervalSince($0.start) / max($0.duration, 1) }
                switch slot.family {
                case .accessoryCircular:
                    ZStack {
                        AccessoryWidgetBackground()
                        // The arc keeps to the top of the circle, so its
                        // horizon ends above the time instead of crossing it.
                        SunArc(progress: progress, slot: slot)
                            .padding(EdgeInsets(top: 6, leading: 9, bottom: 27, trailing: 9))
                        VStack(spacing: -2) {
                            Spacer()
                            Text(r.short)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .minimumScaleFactor(0.6)
                            Text(r.label == "Sunset" ? "SET" : "RISE")
                                .font(.system(size: 7.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.bottom, 4)
                    }
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Label("\(r.label) \(r.value)", systemImage: r.symbol)
                                .lineLimit(1)
                                .foregroundStyle(slot.paint(Theme.amber))
                                .accent(slot)
                            Spacer(minLength: 0)
                        }
                        .font(.footnote)
                        SunArc(progress: progress, slot: slot)
                            .frame(maxHeight: .infinity)
                            .padding(.horizontal, 18)
                        HStack {
                            Text(day?.start.placeTime ?? "")
                            Spacer()
                            Text(r.detail ?? "").foregroundStyle(.secondary)
                            Spacer()
                            Text(day?.end.placeTime ?? "")
                        }
                        .font(.system(size: 10))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        AgeTag(note: staleNote(fc, at: entry.date), slot: slot)
                    }
                default:
                    MetricView(entry: entry, metrics: [.sun])
                }
            } else if entry.fc != nil {
                NoData(family: slot.family, what: "No data for sunrise and sunset")
            } else {
                NoData(family: slot.family)
            }
        }
    }
}

// SunArc is the sun's path from the left horizon to the right, with the sun
// on it while it is up.
struct SunArc: View {
    // progress is how far through the day the moment is, below zero before
    // sunrise and above one after sunset, nil without the day.
    let progress: Double?
    // slot is the slot drawn in.
    let slot: Slot

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let r = min(w / 2, h)
            let c = CGPoint(x: w / 2, y: h)
            let up = progress.map { $0 >= 0 && $0 <= 1 } ?? false
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h))
                    p.addLine(to: CGPoint(x: w, y: h))
                }
                .stroke(Color.secondary.opacity(0.6), lineWidth: 1)
                Path { p in
                    p.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                }
                .stroke(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
                if up, let t = progress {
                    Path { p in
                        p.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * t), clockwise: false)
                    }
                    .stroke(slot.paint(Theme.amber), lineWidth: 2)
                    .accent(slot)
                    let a = (180 + 180 * t) * .pi / 180
                    Circle()
                        .fill(slot.paint(Theme.amber))
                        .frame(width: 7, height: 7)
                        .position(x: c.x + r * cos(a), y: c.y + r * sin(a))
                        .accent(slot)
                }
            }
        }
    }
}
