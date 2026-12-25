import SwiftUI

// GaugesCard is the conditions instrument panel: circular gauges for the
// bounded readings and tiles for the rest, with a pressure trend read from the
// hourly series.
struct GaugesCard: View {
    let current: Current
    let hours: [HourlyPoint]
    let today: DailyPoint?
    @Environment(\.cardFills) private var fills
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        GlassSection(title: "Conditions", icon: "gauge.medium", tint: Theme.green) {
            if TextLayout(textSize) == .across {
                HStack(spacing: 0) { rings }
            } else {
                StatGrid(columns: 4, spacing: 14) { rings }
            }
            Divider().overlay(Theme.hair)
            StatGrid(columns: 2, spacing: 14) {
                Stat(label: "Pressure", value: pressure, icon: "gauge.medium", tint: Theme.purple)
                Stat(label: "Dew point", value: "\(f(current.dewPointC))°", icon: "drop.fill", tint: Theme.cyan)
                Stat(label: "Visibility", value: distanceText(current.visibilityKm), icon: "eye.fill", tint: Theme.slate)
                Stat(label: "Rain today", value: rainToday, icon: "umbrella.fill", tint: Theme.rain)
            }
        }
    }

    // rings is the four gauges, in reading order.
    @ViewBuilder
    private var rings: some View {
        ring(
            value: min(current.uvIndex, 11), range: 0...11,
            label: "UV", reading: String(format: "%.0f", current.uvIndex),
            tint: MetricReader.uvColor(current.uvIndex))
        ring(
            value: Double(current.humidity), range: 0...100,
            label: "Humidity", reading: "\(current.humidity)%",
            tint: Theme.blue)
        ring(
            value: Double(current.cloudCover), range: 0...100,
            label: "Cloud", reading: "\(current.cloudCover)%",
            tint: Theme.slate)
        ring(
            value: current.windGustKph, range: 0...max(60, current.windGustKph),
            label: "Gusts", reading: "\(mph(current.windGustKph))",
            tint: Theme.green)
    }

    // ring is one circular gauge with its caption, beside it at the accessibility
    // text sizes. In a card that fills its cell the ring is drawn to scale, so
    // it grows with the card.
    private func ring(value: Double, range: ClosedRange<Double>, label: String, reading: String, tint: Color)
        -> some View {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        let stacked = TextLayout(textSize) == .stacked
        let layout = stacked ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 6))
        return layout {
            if fills {
                let span = range.upperBound - range.lowerBound
                ScalingRing(
                    fraction: span > 0 ? (clamped - range.lowerBound) / span : 0,
                    reading: reading, tint: tint)
            } else {
                Gauge(value: clamped, in: range) {
                    EmptyView()
                } currentValueLabel: {
                    Text(reading)
                        .typeFont(size: 13, weight: .semibold)
                        .foregroundStyle(Theme.text)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(tint)
            }
            Text(label.uppercased())
                .typeFont(size: 9, relativeTo: .caption, weight: .medium)
                .kerning(0.5)
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: stacked ? .leading : .center)
    }

    // pressure renders the pressure with a three hour trend arrow.
    private var pressure: String {
        let reading = pressureText(current.pressureHPa)
        guard let trend = pressureTrend else { return reading }
        let arrow = trend > 1 ? "↑" : trend < -1 ? "↓" : "→"
        return "\(reading) \(arrow)"
    }

    // pressureTrend is the hPa change over the last three hours, nil when the
    // hourly series cannot say.
    private var pressureTrend: Double? {
        let now = Date()
        guard let idx = hours.lastIndex(where: { $0.time <= now }), idx >= 3,
            let cur = hours[idx].pressureHPa, let past = hours[idx - 3].pressureHPa
        else { return nil }
        return cur - past
    }

    // rainToday totals the day's expected precipitation.
    private var rainToday: String {
        guard let sum = today?.precipSumMM else { return imperialUnits() ? "0 in" : "0 mm" }
        return rainText(sum)
    }
}

// ScalingRing is a capacity ring that grows with the space it is given, where
// the system gauge stays one size.
struct ScalingRing: View {
    // fraction is how much of the ring is filled, from zero to one.
    let fraction: Double
    // reading is the value shown in the middle.
    let reading: String
    // tint colors the ring.
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let line = side * 0.11
            ZStack {
                Circle()
                    .stroke(tint.opacity(0.28), lineWidth: line)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(reading)
                    .font(.system(size: side * 0.23, weight: .semibold))
                    .foregroundStyle(Theme.text)
            }
            .padding(line / 2)
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 58, idealWidth: 58, maxWidth: 104, minHeight: 58, idealHeight: 58, maxHeight: 104)
        .padding(.horizontal, 6)
    }
}

// MoonCard shows the lunar phase as a drawn disc with the upcoming phase dates,
// the studied Carrot anatomy.
struct MoonCard: View {
    let moon: MoonInfo
    @Environment(\.cardFills) private var fills

    private static let synodic = 29.530588853

    var body: some View {
        GlassSection(title: "Moon", icon: "moon.stars.fill", tint: Theme.purple) {
            HStack(alignment: .center, spacing: 18) {
                VStack(spacing: 8) {
                    disc
                    Text(moon.name)
                        .typeFont(.headline)
                        .foregroundStyle(Theme.text)
                    Text("Illumination \(Int((moon.illumination * 100).rounded()))%")
                        .typeFont(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(upcoming, id: \.name) { u in
                        HStack(spacing: 10) {
                            MoonDisc(phase: u.phase)
                                .frame(width: 22, height: 22)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(u.name)
                                    .typeFont(.footnote, weight: .semibold)
                                    .foregroundStyle(Theme.text)
                                Text(u.date.formatted(.dateTime.month(.abbreviated).day()))
                                    .typeFont(.caption)
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // disc is the moon as it looks tonight. In a card that fills its cell it
    // grows with the card.
    @ViewBuilder
    private var disc: some View {
        if fills {
            MoonDisc(phase: moon.phase)
                .aspectRatio(1, contentMode: .fit)
                .frame(minWidth: 110, idealWidth: 110, maxWidth: 170, minHeight: 110, idealHeight: 110, maxHeight: 170)
        } else {
            MoonDisc(phase: moon.phase)
                .frame(width: 110, height: 110)
        }
    }

    // upcoming lists the next four principal phases with their dates.
    private var upcoming: [(name: String, phase: Double, date: Date)] {
        let targets: [(String, Double)] = [
            ("First quarter", 0.25), ("Full moon", 0.5), ("Last quarter", 0.75), ("New moon", 0.0),
        ]
        return targets.map { name, target in
            var delta = (target - moon.phase).truncatingRemainder(dividingBy: 1)
            if delta <= 0 { delta += 1 }
            return (name, target, Date().addingTimeInterval(delta * Self.synodic * 86400))
        }
        .sorted { $0.2 < $1.2 }
    }
}

// MoonDisc draws the lit and dark portions of the moon for a phase, terminator
// included, without any image assets.
struct MoonDisc: View {
    // phase runs 0 new moon through 0.5 full back to 1.
    let phase: Double

    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let dark = Color(red: 0.16, green: 0.18, blue: 0.28)
            let lit = Color(red: 0.92, green: 0.9, blue: 0.82)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(dark))

            // The lit fraction grows from the right while waxing and shrinks
            // from the left while waning; the terminator is a half-ellipse.
            let waxing = phase <= 0.5
            let f = phase <= 0.5 ? phase * 2 : (1 - phase) * 2
            var litPath = Path()
            let half = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            if waxing {
                litPath.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            } else {
                litPath.addArc(center: c, radius: r, startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
            }
            litPath.closeSubpath()
            ctx.fill(litPath, with: .color(lit))

            // The terminator ellipse eats into or extends the lit half.
            let tw = abs(1 - 2 * f) * r
            let tRect = CGRect(x: c.x - tw, y: c.y - r, width: 2 * tw, height: 2 * r)
            let bulge = f < 0.5
            ctx.fill(
                Path(ellipseIn: tRect),
                with: .color(bulge ? dark : lit))
            _ = half
        }
        .clipShape(Circle())
    }
}
