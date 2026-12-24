import SwiftUI
import WidgetKit

// PhoneWidgetSize is a phone or Mac widget slot. The faces take it as a value
// rather than reading the widget's family, so the app can draw them too.
enum PhoneWidgetSize: String, CaseIterable, Sendable {
    case circular, rectangular, inline, small, medium, large, extraLarge, extraLargePortrait

    // title names the slot, e.g. "Lock Screen, round".
    var title: String {
        switch self {
        case .circular: "Lock Screen, round"
        case .rectangular: "Lock Screen, wide"
        case .inline: "Lock Screen, beside the clock"
        case .small: "Home Screen, small"
        case .medium: "Home Screen, medium"
        case .large: "Home Screen, large"
        case .extraLarge: "Extra large"
        case .extraLargePortrait: "Extra large, tall"
        }
    }

    // points is the slot's size on a 6.3 inch iPhone, and on a Mac for the
    // landscape extra large, which the app's drawings use.
    var points: CGSize {
        switch self {
        case .circular: CGSize(width: 72, height: 72)
        case .rectangular: CGSize(width: 172, height: 76)
        case .inline: CGSize(width: 250, height: 22)
        case .small: CGSize(width: 170, height: 170)
        case .medium: CGSize(width: 364, height: 170)
        case .large: CGSize(width: 364, height: 382)
        case .extraLarge: CGSize(width: 715, height: 345)
        case .extraLargePortrait: CGSize(width: 364, height: 594)
        }
    }

    // lockScreen reports a Lock Screen slot, which draws on the system's
    // own backdrop.
    var lockScreen: Bool { self == .circular || self == .rectangular || self == .inline }
}

// FacePlace is the place line at the top of a Home Screen face, marked with
// an arrow for the phone's own location.
struct FacePlace: View {
    // palette is the palette this view draws in, the app's own unless a widget picks one.
    @Environment(\.palette) private var palette
    // name is the place's name.
    let name: String
    // here reports the phone's own location.
    var here = false
    // look is the full color or tinted look.
    var look = GaugeLook.full

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: here ? "location.fill" : "mappin")
                .font(.system(size: 9, weight: .bold))
            Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(look.accent(palette.accent))
        .widgetAccentable()
    }
}

// FaceEmpty is what a face shows before its first forecast, or before Skua has
// any place to look.
struct FaceEmpty: View {
    // palette is the palette this view draws in, the app's own unless a widget picks one.
    @Environment(\.palette) private var palette
    // size is the slot drawn in.
    let size: PhoneWidgetSize
    // hasPlace is false when Skua has nowhere to look yet.
    var hasPlace = true

    var body: some View {
        switch size {
        case .inline where !hasPlace: Text("Open Skua")
        case .circular where !hasPlace:
            ZStack {
                AccessoryWidgetBackground()
                Text("Open Skua").font(.system(size: 12, weight: .semibold)).multilineTextAlignment(.center)
            }
        case .rectangular where !hasPlace:
            Text("Open Skua to choose a place").font(.system(size: 14, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .inline: Text("Skua: open the app")
        case .circular: ZStack { AccessoryWidgetBackground(); Text("--") }
        default:
            VStack(spacing: 6) {
                Image(systemName: "cloud.fill").font(.system(size: 22))
                Text(hasPlace ? "Open Skua to load the forecast" : "Open Skua to choose a place").font(.system(size: 12, weight: .medium))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(palette.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// DesignWidgetFace draws a design made in the complication builder, or a
// ready-made one, as a phone widget: on its own on the Lock Screen, and on
// the Home Screen with the place, its name, and a legend of its values.
struct DesignWidgetFace: View {
    // palette is the palette this view draws in, the app's own unless a widget picks one.
    @Environment(\.palette) private var palette
    // design is the design and its name.
    let design: SavedDesign
    // fc is the forecast read, nil before the first one.
    let fc: Forecast?
    // place is the place's name.
    let place: String
    // here reports the phone's own location.
    var here = false
    // date is the moment drawn.
    let date: Date
    // size is the slot drawn in.
    let size: PhoneWidgetSize
    // look is the full color, tinted, or Lock Screen look.
    var look = GaugeLook.full
    // hasPlace is false when Skua has nowhere to look yet.
    var hasPlace = true

    var body: some View {
        if let fc {
            face(fc, PhoneDesigns.drawn(design.design))
        } else {
            FaceEmpty(size: size, hasPlace: hasPlace)
        }
    }

    // face lays the design out for the slot.
    @ViewBuilder
    private func face(_ fc: Forecast, _ d: Design) -> some View {
        switch size {
        case .circular:
            ZStack {
                AccessoryWidgetBackground()
                DesignView(design: d, fc: fc, date: date, look: look).padding(1)
            }
        case .rectangular:
            DesignView(design: d, fc: fc, date: date, look: look)
        case .inline:
            ViewThatFits {
                Text(DesignText.line(d.fitted.slots, fc, at: date) ?? "Skua")
                Text(DesignText.line(Array(d.fitted.slots.prefix(1)), fc, at: date) ?? "Skua")
            }
        case .small:
            small(fc, d)
        default:
            if d.template.family == .rectangular { wide(fc, d) } else { ringBeside(fc, d) }
        }
    }

    // homeLook is the look on the Home Screen, where rings draw lighter.
    private var homeLook: GaugeLook {
        switch size {
        case .circular, .rectangular, .inline: look
        default: look.homed
        }
    }

    // header is the place. Each gauge carries its own label, so the
    // design's name would only repeat them.
    private var header: some View {
        HStack(spacing: 6) {
            FacePlace(name: place, here: here, look: look)
            Spacer(minLength: 4)
        }
    }

    // small is the design filling the square under the place, its name below.
    private func small(_ fc: Forecast, _ d: Design) -> some View {
        VStack(spacing: 6) {
            HStack { FacePlace(name: place, here: here, look: look); Spacer(minLength: 0) }
            DesignView(design: d, fc: fc, date: date, look: homeLook)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(design.name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(14)
    }

    // ringBeside is a round design on the left and its values listed on the
    // right, one row each.
    private func ringBeside(_ fc: Forecast, _ d: Design) -> some View {
        HStack(spacing: 16) {
            DesignView(design: d, fc: fc, date: date, look: homeLook)
                .frame(width: 124, height: 124)
            VStack(alignment: .leading, spacing: 0) {
                header
                Spacer(minLength: 6)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(PhoneDesigns.legend(d).prefix(3), id: \.self) { m in
                        LegendRow(reading: MetricReader.read(m, fc, at: date), metric: m, look: look,
                                  note: Self.note(m, fc, at: date))
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
    }

    // note is a legend row's line under its name where the reading's own
    // detail does not suit the row: the sky in words for the conditions,
    // whose value is the temperature, and the minute forecast's few words
    // for the chance of rain while rain is near.
    static func note(_ m: WeatherMetric, _ fc: Forecast, at date: Date) -> String? {
        if m == .condition { return MetricReader.read(m, fc, at: date)?.value }
        guard m == .rainChance else { return nil }
        switch Nowcast.outlook(fc, now: date) {
        case .starts, .falling: return Nowcast.short(fc, now: date)
        case .dry, .unknown: return nil
        }
    }

    // wide is a rectangular design across the widget under the place and its
    // name.
    private func wide(_ fc: Forecast, _ d: Design) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            DesignView(design: d, fc: fc, date: date, look: homeLook)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

// LegendRow is one value beside a Home Screen design: its symbol, its name
// and detail, and the value.
struct LegendRow: View {
    // palette is the palette this view draws in, the app's own unless a widget picks one.
    @Environment(\.palette) private var palette
    // reading is the value read, nil when the forecast lacks it.
    let reading: MetricReading?
    // metric is the metric, for its name when the reading is missing.
    let metric: WeatherMetric
    // look is the full color or tinted look.
    let look: GaugeLook
    // note replaces the reading's detail, nil to keep it.
    var note: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: reading?.symbol ?? metric.symbol)
                .font(.system(size: 13, weight: .semibold))
                .symbolRenderingMode(look.accented ? .monochrome : .multicolor)
                .foregroundStyle(look.accent(reading?.tint ?? .white))
                .widgetAccentable()
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(metric == .sun ? (reading?.label ?? metric.title) : reading?.heading ?? metric.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.text)
                if let detail = note ?? reading?.detail {
                    Text(detail).font(.system(size: 10.5)).foregroundStyle(palette.muted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Text(reading.map(Self.value) ?? "--")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    // value is the reading's value, kept short for the row's right edge.
    static func value(_ r: MetricReading) -> String {
        switch r.metric {
        case .condition, .rainNextHour, .bonxie, .moon, .bestHour: r.short
        default: r.value
        }
    }
}
