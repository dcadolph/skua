import SwiftUI
import WidgetKit

// GaugeLook is how a design is drawn: in full color, or for a tinted face.
// A tinted face recolors a complication by its alpha alone: the accent group
// takes the face's color and the rest turns white. The views here pick what
// goes in each group, and keep every fill opaque so nothing fades.
struct GaugeLook: Equatable {
    // accented reports a tinted face.
    var accented = false
    // previewTint is the face's color where the app draws the tint itself,
    // in the builder and the debug gallery. It is nil on a face, where the
    // system applies the color.
    var previewTint: Color? = nil
    // vibrant reports a phone Lock Screen, where the system draws every
    // color as a shade of one tint by its brightness.
    var vibrant = false
    // home reports a Home Screen widget, which draws lighter: thinner rings,
    // a fainter track, and a smaller percent sign.
    var home = false

    // full is the full color look.
    static let full = GaugeLook()

    // homed is this look on a Home Screen widget.
    var homed: GaugeLook {
        var l = self
        l.home = true
        return l
    }

    // ring scales a ring's stroke width.
    var ring: CGFloat { home ? 0.78 : 1 }

    // tinted is the tinted look drawn in a face color, for previews.
    static func tinted(_ color: Color) -> GaugeLook { GaugeLook(accented: true, previewTint: color) }

    // accent is the style for content in the accent group: its own colors in
    // full color, and on a tinted face the face's color.
    func accent(_ style: some ShapeStyle) -> AnyShapeStyle {
        accented ? AnyShapeStyle(previewTint ?? .white) : AnyShapeStyle(style)
    }

    // plain is the style for content outside the accent group: its own colors
    // in full color, and white on a tinted face.
    func plain(_ style: some ShapeStyle) -> AnyShapeStyle {
        accented ? AnyShapeStyle(Color.white) : AnyShapeStyle(style)
    }

    // vibrantLook is the phone Lock Screen look.
    static let vibrantLook = GaugeLook(accented: true, vibrant: true)

    // second is the style for a second gauge's fill outside the accent
    // group: as plain, except on a vibrant Lock Screen, where it is a
    // lighter white so two gauges still read apart.
    func second(_ style: some ShapeStyle) -> AnyShapeStyle {
        vibrant ? AnyShapeStyle(Color.white.opacity(0.55)) : plain(style)
    }

    // track is the unfilled part of a gauge, a little stronger on a tinted
    // face, where it has no color to set it apart.
    var track: Color { Color.white.opacity(accented ? 0.26 : home ? 0.14 : 0.17) }

    // value writes a reading's value, with a trailing percent sign drawn at
    // the given smaller size on a Home Screen widget.
    func value(_ text: String, percentSize: CGFloat) -> Text {
        guard home, text.hasSuffix("%"), text.count > 1 else { return Text(text) }
        return Text(text.dropLast()) + Text("%").font(.system(size: percentSize, weight: .medium, design: .rounded))
    }

    // dim is the style for small labels.
    var dim: Color { Color.white.opacity(0.62) }
}

// Arc is part of a circle's edge: it starts at an angle, measured clockwise
// from three o'clock, and sweeps clockwise, or the other way when the sweep
// is negative. It is inset so a stroke of the given width stays inside.
struct Arc: Shape {
    // start is the starting angle in degrees.
    var start: Double
    // sweep is how far the arc runs in degrees.
    var sweep: Double
    // width is the stroke width the arc is inset for.
    var width: CGFloat

    // path draws the arc in the largest circle the rectangle holds.
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY), radius: max(0, min(rect.width, rect.height) / 2 - width / 2),
            startAngle: .degrees(start), endAngle: .degrees(start + sweep), clockwise: sweep < 0)
        return p
    }
}

// ArcGauge draws a reading along an arc: a faint track for the whole scale,
// and over it the fill up to the reading, in the scale's colors. An empty
// gauge keeps a dot at its start, so the scale still has a beginning.
struct ArcGauge: View {
    // reading is the value drawn, nil for an empty track.
    let reading: GaugeReading?
    // start is the angle the scale starts at, in degrees.
    let start: Double
    // sweep is how far the scale runs, negative to run counterclockwise.
    let sweep: Double
    // width is the stroke width.
    let width: CGFloat
    // look is the full color or tinted look.
    let look: GaugeLook
    // accent puts the fill in the accent group. A second ring leaves it out,
    // so a tinted face shows two rings in two tones.
    var accent = true

    var body: some View {
        let width = width * look.ring
        let stroke = StrokeStyle(lineWidth: width, lineCap: .round)
        ZStack {
            Arc(start: start, sweep: sweep, width: width).stroke(look.track, style: stroke)
            if let reading, let fraction = reading.fraction {
                Arc(start: start, sweep: sweep * max(fraction, 0.001), width: width)
                    .stroke(accent ? look.accent(ramp(reading.stops)) : look.second(ramp(reading.stops)), style: stroke)
                    .widgetAccentable(accent)
            }
        }
    }

    // ramp spreads the scale's colors along the whole arc, so the fill's tip
    // shows the color of the place it has reached.
    private func ramp(_ stops: [Color]) -> AngularGradient {
        let colors = stops.isEmpty ? [Color.white] : stops
        if sweep < 0 {
            return AngularGradient(
                colors: colors.reversed(), center: .center, startAngle: .degrees(start + sweep), endAngle: .degrees(start))
        }
        return AngularGradient(colors: colors, center: .center, startAngle: .degrees(start), endAngle: .degrees(start + sweep))
    }
}

// BarGauge draws a reading along a bar, track and fill, as ArcGauge does
// along an arc.
struct BarGauge: View {
    // reading is the value drawn, nil for an empty track.
    let reading: GaugeReading?
    // look is the full color or tinted look.
    let look: GaugeLook

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .leading) {
                Capsule().fill(look.track)
                if let reading, let fraction = reading.fraction {
                    Capsule()
                        .fill(look.accent(LinearGradient(
                            colors: reading.stops.isEmpty ? [.white] : reading.stops, startPoint: .leading, endPoint: .trailing)))
                        .frame(width: w)
                        .mask(alignment: .leading) { Capsule().frame(width: max(h, w * fraction)) }
                        .widgetAccentable()
                }
            }
        }
    }
}

// GaugeValue is the middle of a gauge: the number, with its unit under it
// when it has one, or a symbol for the sky and the moon.
struct GaugeValue: View {
    // reading is the value shown, nil when the forecast lacks it.
    let reading: MetricReading?
    // size is the number's font size.
    let size: CGFloat
    // look is the full color or tinted look.
    let look: GaugeLook
    // showUnit draws the unit under the number. A face with a caption puts
    // the unit there instead.
    var showUnit = true

    var body: some View {
        if let reading {
            if reading.metric.pictured {
                Image(systemName: reading.symbol)
                    .symbolRenderingMode(look.accented ? .monochrome : .multicolor)
                    .font(.system(size: size * 1.15))
            } else {
                VStack(spacing: -size * 0.12) {
                    let scale = reading.short.count > 4 ? 0.8 : reading.short.count == 4 ? 0.84 : 1
                    look.value(reading.short, percentSize: size * scale * 0.55)
                        .font(.system(size: size * scale, weight: .semibold, design: .rounded))
                        .minimumScaleFactor(0.55)
                        .lineLimit(1)
                    if showUnit, let unit = reading.unit {
                        Text(unit).font(.system(size: size * 0.46, weight: .medium)).foregroundStyle(look.dim)
                    }
                }
            }
        } else {
            Text("--").font(.system(size: size, weight: .semibold, design: .rounded))
        }
    }
}

// GaugeCaption is the small capital label under a half ring's value.
struct GaugeCaption: View {
    // text is the label.
    let text: String
    // size is the font size.
    let size: CGFloat
    // look is the full color or tinted look.
    let look: GaugeLook
    // unit keeps the text's case, since a unit such as "inHg" or "hPa"
    // changes meaning in capitals.
    var unit = false

    var body: some View {
        Text(unit ? text : text.uppercased())
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .foregroundStyle(look.dim)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

// DesignView draws a design from the forecast at a moment. Every number comes
// from the forecast: a slot the forecast has nothing for shows two dashes and
// an empty track.
struct DesignView: View {
    // design is what to draw.
    let design: Design
    // fc is the forecast read.
    let fc: Forecast
    // date is the moment drawn.
    let date: Date
    // imperial picks the units.
    var imperial = imperialUnits()
    // look is the full color or tinted look.
    var look = GaugeLook.full
    // stale is the data's age once it is old, nil while fresh.
    var stale: String? = nil

    var body: some View {
        content
            .foregroundStyle(look.plain(Color.white))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(DesignText.spoken(design, fc, at: date, imperial: imperial))
    }

    // content lays the design out by its template.
    @ViewBuilder
    private var content: some View {
        switch design.template {
        case .rings:
            RingsFace(outer: gauge(0), inner: gauge(1), center: value(2), look: look)
        case .halves:
            HalvesFace(outer: gauge(0), inner: gauge(1), center: value(2), look: look)
        case .twin:
            TwinFace(left: gauge(0), right: gauge(1), center: value(2), look: look)
        case .ring:
            RingFace(ring: gauge(0), center: value(1), look: look)
        case .half:
            HalfFace(ring: gauge(0), center: value(1), look: look)
        case .cornerGauge:
            CornerGaugePreview(reading: gauge(0), look: look)
        case .trio:
            TrioGauges(gauges: [gauge(0), gauge(1), gauge(2)], metrics: design.fitted.slots, values: [value(0), value(1), value(2)],
                       look: look, stale: stale)
        case .pair:
            PairGauges(gauges: [gauge(0), gauge(1)], metrics: design.fitted.slots, look: look, stale: stale)
        case .gaugeText:
            GaugeTextRow(gauge: gauge(0), value: value(0), metric: design.metric(0), text: value(1).map(DesignText.brief),
                         look: look, stale: stale)
        case .bars:
            BarsGauges(gauges: [gauge(0), gauge(1), gauge(2)], metrics: design.fitted.slots, look: look, stale: stale)
        case .line:
            Text(DesignText.line(design.fitted.slots, fc, at: date, imperial: imperial) ?? "No forecast for these")
                .lineLimit(1)
        }
    }

    // gauge reads a slot's metric on its scale.
    private func gauge(_ i: Int) -> GaugeReading? {
        GaugeReader.read(design.metric(i), fc, at: date, imperial: imperial)
    }

    // value reads a slot's metric as text.
    private func value(_ i: Int) -> MetricReading? {
        MetricReader.read(design.metric(i), fc, at: date, imperial: imperial)
    }
}

// Square lays its content out in the largest centered square, and hands it
// the square's side and a unit one fiftieth of it, the size the circular
// designs are drawn in.
struct Square<Content: View>: View {
    // content draws for a side and a unit.
    @ViewBuilder let content: (_ side: CGFloat, _ unit: CGFloat) -> Content

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            content(side, side / 50)
                .frame(width: side, height: side)
                .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

// RingFace is one three-quarter ring around a value, with the value's symbol
// in the ring's opening.
struct RingFace: View {
    // ring is the ring's reading.
    let ring: GaugeReading?
    // center is the middle value.
    let center: MetricReading?
    // look is the full color or tinted look.
    let look: GaugeLook

    var body: some View {
        Square { side, u in
            ZStack {
                ArcGauge(reading: ring, start: 135, sweep: 270, width: 5.5 * u, look: look)
                GaugeValue(reading: center, size: 15 * u, look: look)
                    .frame(width: 34 * u)
                    .offset(y: -1.5 * u)
                OpeningSymbol(ring: ring, center: center, size: 8.5 * u, look: look)
                    .position(x: side / 2, y: side - 6 * u)
            }
        }
    }
}

// OpeningSymbol is the small symbol in a ring's opening. It names the middle
// value, or the ring when the middle is itself a symbol.
struct OpeningSymbol: View {
    // ring is the ring's reading.
    let ring: GaugeReading?
    // center is the middle value.
    let center: MetricReading?
    // size is the symbol's font size.
    let size: CGFloat
    // look is the full color or tinted look.
    let look: GaugeLook

    var body: some View {
        let pictured = center?.metric.pictured ?? false
        let name = pictured ? ring?.symbol : center?.symbol
        let tint = pictured ? ring?.tint : center?.tint
        if let name {
            Image(systemName: name)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(look.plain(tint ?? .white))
        }
    }
}

// HalfFace is one half ring over a value and its label.
struct HalfFace: View {
    // ring is the ring's reading.
    let ring: GaugeReading?
    // center is the middle value.
    let center: MetricReading?
    // look is the full color or tinted look.
    let look: GaugeLook

    var body: some View {
        Square { side, u in
            ZStack {
                ArcGauge(reading: ring, start: 180, sweep: 180, width: 6 * u, look: look)
                    .frame(width: 46 * u, height: 46 * u)
                    .position(x: side / 2, y: 30 * u)
                GaugeValue(reading: center, size: 14 * u, look: look, showUnit: false)
                    .frame(width: 26.5 * u)
                    .position(x: side / 2, y: 28 * u)
                GaugeCaption(text: Self.caption(center), size: 7.5 * u, look: look, unit: center?.unit != nil)
                    .frame(width: 36 * u)
                    .position(x: side / 2, y: 42 * u)
            }
        }
    }

    // caption is the label under the value, empty without a reading.
    static func caption(_ r: MetricReading?) -> String {
        r.map(DesignText.caption) ?? ""
    }
}

// RingsFace is two three-quarter rings around a value. On a tinted face the
// outer ring takes the face's color and the inner one stays white, so they
// still read as two.
struct RingsFace: View {
    // outer is the outer ring's reading.
    let outer: GaugeReading?
    // inner is the inner ring's reading.
    let inner: GaugeReading?
    // center is the middle value.
    let center: MetricReading?
    // look is the full color or tinted look.
    let look: GaugeLook

    var body: some View {
        Square { side, u in
            ZStack {
                ArcGauge(reading: outer, start: 135, sweep: 270, width: 4.6 * u, look: look)
                ArcGauge(reading: inner, start: 135, sweep: 270, width: 4.6 * u, look: look, accent: false)
                    .padding(6.4 * u)
                GaugeValue(reading: center, size: 12.5 * u, look: look, showUnit: false)
                    .frame(width: 24 * u)
                    .offset(y: -1 * u)
                OpeningSymbol(ring: outer, center: center, size: 7.5 * u, look: look)
                    .position(x: side / 2, y: side - 5.5 * u)
            }
        }
    }
}

// HalvesFace is two half rings over a value and its label, colored like
// RingsFace on a tinted face.
struct HalvesFace: View {
    // outer is the outer ring's reading.
    let outer: GaugeReading?
    // inner is the inner ring's reading.
    let inner: GaugeReading?
    // center is the middle value.
    let center: MetricReading?
    // look is the full color or tinted look.
    let look: GaugeLook

    var body: some View {
        Square { side, u in
            ZStack {
                ArcGauge(reading: outer, start: 180, sweep: 180, width: 4.6 * u, look: look)
                    .frame(width: 48 * u, height: 48 * u)
                    .position(x: side / 2, y: 31 * u)
                ArcGauge(reading: inner, start: 180, sweep: 180, width: 4.6 * u, look: look, accent: false)
                    .frame(width: 35.2 * u, height: 35.2 * u)
                    .position(x: side / 2, y: 31 * u)
                GaugeValue(reading: center, size: 12.5 * u, look: look, showUnit: false)
                    .frame(width: 21 * u)
                    .position(x: side / 2, y: 28.5 * u)
                GaugeCaption(text: HalfFace.caption(center), size: 7 * u, look: look, unit: center?.unit != nil)
                    .frame(width: 34 * u)
                    .position(x: side / 2, y: 42.5 * u)
            }
        }
    }
}

// TwinFace is an arc on each side of a value, each filling from the bottom
// up. On a tinted face the left arc takes the face's color and the right one
// stays white.
struct TwinFace: View {
    // left is the left arc's reading.
    let left: GaugeReading?
    // right is the right arc's reading.
    let right: GaugeReading?
    // center is the middle value.
    let center: MetricReading?
    // look is the full color or tinted look.
    let look: GaugeLook

    var body: some View {
        Square { _, u in
            ZStack {
                ArcGauge(reading: left, start: 118, sweep: 124, width: 5.5 * u, look: look)
                ArcGauge(reading: right, start: 62, sweep: -124, width: 5.5 * u, look: look, accent: false)
                VStack(spacing: -1 * u) {
                    GaugeValue(reading: center, size: 16 * u, look: look, showUnit: false)
                    GaugeCaption(text: HalfFace.caption(center), size: 7 * u, look: look, unit: center?.unit != nil)
                }
                .frame(width: 34 * u)
            }
        }
    }
}

// StaleTag is the small note that the data is old.
struct StaleTag: View {
    // note is the age text, e.g. "45m old".
    let note: String
    // look is the full color or tinted look.
    let look: GaugeLook

    var body: some View {
        Label(note, systemImage: "clock")
            .font(.caption2)
            .foregroundStyle(look.plain(Theme.amber))
            .lineLimit(1)
    }
}

// TrioGauges is three ring gauges in a row, each over its label.
struct TrioGauges: View {
    // gauges are the three readings.
    let gauges: [GaugeReading?]
    // metrics are the three metrics, for the labels of missing readings.
    let metrics: [WeatherMetric]
    // values are the three readings as text, for the gauges' middles.
    let values: [MetricReading?]
    // look is the full color or tinted look.
    let look: GaugeLook
    // stale is the data's age once it is old, nil while fresh.
    let stale: String?

    var body: some View {
        GeometryReader { geo in
            let k = geo.size.height / 82
            let label = 13 * k
            let side = min((geo.size.width - 12) / 3, geo.size.height - label - 1)
            VStack(spacing: 1) {
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { i in
                        RingFace(ring: gauges[i], center: values[i], look: look)
                            .frame(width: side, height: side)
                            .frame(maxWidth: .infinity)
                    }
                }
                if let stale {
                    StaleTag(note: stale, look: look).frame(height: label)
                } else {
                    HStack(spacing: 0) {
                        ForEach(0..<3, id: \.self) { i in
                            Text(gauges[i]?.tag ?? metrics[i].label)
                                .font(.system(size: 10.5 * k, weight: .medium))
                                .foregroundStyle(look.dim)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: label)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .padding(.horizontal, 2)
    }
}

// PairGauges is two wide half rings side by side, each over its value and
// its label.
struct PairGauges: View {
    // gauges are the two readings.
    let gauges: [GaugeReading?]
    // metrics are the two metrics, for the labels of missing readings.
    let metrics: [WeatherMetric]
    // look is the full color or tinted look.
    let look: GaugeLook
    // stale is the data's age once it is old, nil while fresh.
    let stale: String?

    var body: some View {
        GeometryReader { geo in
            let k = geo.size.height / 82
            let label = 15 * k
            let width = 8 * k
            let radius = min((geo.size.width - 10) / 4, geo.size.height - label - width / 2 - 2)
            VStack(spacing: 2) {
                HStack(spacing: 10) {
                    ForEach(0..<2, id: \.self) { i in
                        half(gauges[i], radius: radius, width: width, k: k, accent: i == 0)
                            .frame(maxWidth: .infinity)
                    }
                }
                if let stale {
                    StaleTag(note: stale, look: look).frame(height: label)
                } else {
                    HStack(spacing: 10) {
                        ForEach(0..<2, id: \.self) { i in
                            HStack(spacing: 3) {
                                Image(systemName: gauges[i]?.symbol ?? metrics[i].symbol)
                                    .font(.system(size: 10 * k, weight: .semibold))
                                    .foregroundStyle(look.plain(gauges[i]?.tint ?? .white))
                                Text(gauges[i]?.tag ?? metrics[i].label)
                                    .font(.system(size: 11.5 * k, weight: .medium))
                                    .foregroundStyle(look.dim)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: label)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // half is one half ring with its value standing on the ring's base line.
    private func half(_ g: GaugeReading?, radius: CGFloat, width: CGFloat, k: CGFloat, accent: Bool) -> some View {
        ZStack(alignment: .bottom) {
            ArcGauge(reading: g, start: 180, sweep: 180, width: width, look: look, accent: accent)
                .frame(width: radius * 2, height: radius * 2)
                .frame(height: radius + width / 2, alignment: .top)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                look.value(g?.value ?? "--", percentSize: 12 * k)
                    .font(.system(size: 21 * k, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let unit = g?.unit {
                    Text(unit).font(.system(size: 10 * k, weight: .medium)).foregroundStyle(look.dim)
                }
            }
            .frame(width: radius * 1.5)
            .offset(y: 3 * k)
        }
    }
}

// GaugeTextRow is one ring gauge beside its name, a line of text from a
// second metric, and the gauge's own detail.
struct GaugeTextRow: View {
    // gauge is the ring's reading.
    let gauge: GaugeReading?
    // value is the gauge's metric as text, for its middle and for the detail
    // under its name.
    let value: MetricReading?
    // metric is the gauge's metric, for its name.
    let metric: WeatherMetric
    // text is the line of text, nil when the forecast lacks its metric.
    let text: String?
    // look is the full color or tinted look.
    let look: GaugeLook
    // stale is the data's age once it is old, nil while fresh.
    let stale: String?

    var body: some View {
        GeometryReader { geo in
            let k = geo.size.height / 82
            let side = min(geo.size.height, 68 * k)
            HStack(spacing: 8 * k) {
                RingFace(ring: gauge, center: value, look: look)
                    .frame(width: side, height: side)
                VStack(alignment: .leading, spacing: 1) {
                    Text(metric == .sun ? (gauge?.tag ?? metric.label) : metric.title)
                        .font(.system(size: 13 * k, weight: .semibold))
                        .foregroundStyle(look.accent(gauge?.tint ?? .white))
                        .widgetAccentable()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if let stale {
                        StaleTag(note: stale, look: look)
                    } else if let detail = value?.detail {
                        Text(detail)
                            .font(.system(size: 11 * k))
                            .foregroundStyle(look.dim)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                    }
                    Text(text ?? "--")
                        .font(.system(size: 16 * k, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.top, 2 * k)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

// BarsGauges is three bars stacked, each with its symbol, its label, and its
// value.
struct BarsGauges: View {
    // gauges are the three readings.
    let gauges: [GaugeReading?]
    // metrics are the three metrics, for the labels of missing readings.
    let metrics: [WeatherMetric]
    // look is the full color or tinted look.
    let look: GaugeLook
    // stale is the data's age once it is old, nil while fresh.
    let stale: String?

    var body: some View {
        GeometryReader { geo in
            let k = geo.size.height / 82
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    HStack(spacing: 5 * k) {
                        Image(systemName: gauges[i]?.symbol ?? metrics[i].symbol)
                            .font(.system(size: 11 * k, weight: .semibold))
                            .foregroundStyle(look.plain(gauges[i]?.tint ?? .white))
                            .frame(width: 16 * k)
                        Text(gauges[i]?.tag ?? metrics[i].label)
                            .font(.system(size: 11.5 * k, weight: .medium))
                            .foregroundStyle(look.dim)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: 42 * k, alignment: .leading)
                        BarGauge(reading: gauges[i], look: look).frame(height: 7 * k)
                        Text(gauges[i].map { [$0.value, $0.unit].compactMap { $0 }.joined(separator: " ") } ?? "--")
                            .font(.system(size: 12.5 * k, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: 46 * k, alignment: .trailing)
                    }
                    .frame(maxHeight: .infinity)
                }
                if let stale {
                    StaleTag(note: stale, look: look)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .padding(.horizontal, 3)
    }
}

// CornerGaugePreview draws a corner gauge as the top left of a watch screen:
// the value in the corner and its gauge on an arc around the screen's
// middle. A face curves the gauge itself, so this drawing is only for the
// builder's preview and the debug gallery.
struct CornerGaugePreview: View {
    // reading is the gauge's reading.
    let reading: GaugeReading?
    // look is the full color or tinted look.
    let look: GaugeLook

    // tile is the side of the drawn corner of the screen.
    static let tile: CGFloat = 84
    // screen is the 45mm screen the corner belongs to.
    private let screen = CGSize(width: 198, height: 242)
    // mid is the screen's middle in the tile's coordinates.
    private let mid = CGPoint(x: 99, y: 121)
    // radius is the arc the gauge follows.
    private let radius: CGFloat = 92
    // from is the arc's lower left end in degrees.
    private let from = 213.0
    // to is the arc's upper right end in degrees.
    private let to = 251.0

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 34)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                .frame(width: screen.width, height: screen.height)
            Text(reading?.value ?? "--")
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.55)
                .lineLimit(1)
                .frame(width: 38, height: 38)
                .position(x: 26, y: 28)
            let track = Path { p in
                p.addArc(center: mid, radius: radius, startAngle: .degrees(from + 7), endAngle: .degrees(to - 7), clockwise: false)
            }
            let stroke = StrokeStyle(lineWidth: 4, lineCap: .round)
            track.stroke(look.track, style: stroke)
            if let reading, let fraction = reading.fraction {
                track
                    .stroke(look.accent(LinearGradient(
                        colors: reading.stops.isEmpty ? [.white] : reading.stops, startPoint: unit(from + 7), endPoint: unit(to - 7))),
                            style: stroke)
                    .mask { track.trim(from: 0, to: max(0.02, fraction)).stroke(style: stroke) }
                    .frame(width: screen.width, height: screen.height)
                    .widgetAccentable()
                Text(reading.low).font(.system(size: 8, weight: .semibold)).position(point(from))
                Text(reading.high).font(.system(size: 8, weight: .semibold)).position(point(to))
            }
        }
        .frame(width: Self.tile, height: Self.tile, alignment: .topLeading)
        .clipped()
    }

    // unit is where an angle lands on the arc as a share of the screen, for
    // a gradient that runs along the gauge.
    private func unit(_ deg: Double) -> UnitPoint {
        UnitPoint(x: point(deg).x / screen.width, y: point(deg).y / screen.height)
    }

    // point is where an angle lands on the gauge's arc.
    private func point(_ deg: Double) -> CGPoint {
        CGPoint(x: mid.x + radius * cos(deg * .pi / 180), y: mid.y + radius * sin(deg * .pi / 180))
    }
}

// DesignPreview draws a design at the size of its slot on a 45mm watch, or a
// multiple of it, for the builder, the watch's list of designs, and the
// debug gallery.
struct DesignPreview: View {
    // design is what to draw.
    let design: Design
    // fc is the forecast read.
    let fc: Forecast
    // date is the moment drawn.
    let date: Date
    // imperial picks the units.
    var imperial = imperialUnits()
    // look is the full color or tinted look.
    var look = GaugeLook.full
    // scale multiplies the slot's size.
    var scale: CGFloat = 1

    // size is a family's slot on a 45mm watch, from the Human Interface
    // Guidelines' complication sizes. The corner is the drawn corner of the
    // screen, and the inline slot is one line.
    static func size(_ family: DesignFamily) -> CGSize {
        switch family {
        case .circular: CGSize(width: 50, height: 50)
        case .corner: CGSize(width: CornerGaugePreview.tile, height: CornerGaugePreview.tile)
        case .rectangular: CGSize(width: 193, height: 82)
        case .inline: CGSize(width: 193, height: 20)
        }
    }

    var body: some View {
        let s = Self.size(design.template.family)
        DesignView(design: design, fc: fc, date: date, imperial: imperial, look: look)
            .font(.system(size: 15))
            .frame(width: s.width, height: s.height)
            .scaleEffect(scale)
            .frame(width: s.width * scale, height: s.height * scale)
    }
}
