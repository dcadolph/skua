import AppIntents
import SwiftUI
import WidgetKit

// RingChoice is a metric a ring, an arc, or a bar can take in the face
// editor: the metrics that sit on a scale.
enum RingChoice: String, AppEnum, CaseIterable, Sendable {
    case rainChance, rainNextHour, temperature, feelsLike, humidity, uv, wind, gusts
    case cloudCover, sun, moon, dewPoint, pressure, visibility, airQuality

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Gauge value"
    static let caseDisplayRepresentations: [RingChoice: DisplayRepresentation] = [
        .rainChance: "Chance of rain",
        .rainNextHour: "Rain next hour",
        .temperature: "Temperature",
        .feelsLike: "Feels like",
        .humidity: "Humidity",
        .uv: "UV index",
        .wind: "Wind",
        .gusts: "Wind gusts",
        .cloudCover: "Cloud cover",
        .sun: "Daylight",
        .moon: "Moon",
        .dewPoint: "Dew point",
        .pressure: "Pressure",
        .visibility: "Visibility",
        .airQuality: "Air quality",
    ]

    // metric is the weather metric the choice stands for.
    var metric: WeatherMetric { WeatherMetric(rawValue: rawValue) ?? .rainChance }
}

// ValueChoice is a metric a middle value or a line of text can take in the
// face editor: every metric but Bonxie, who has no value to print.
enum ValueChoice: String, AppEnum, CaseIterable, Sendable {
    case temperature, feelsLike, highLow, condition, rainNextHour, rainChance, uv, wind, gusts
    case humidity, dewPoint, pressure, visibility, cloudCover, sun, moon, bestHour, airQuality

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Weather value"
    static let caseDisplayRepresentations: [ValueChoice: DisplayRepresentation] = [
        .temperature: "Temperature",
        .feelsLike: "Feels like",
        .highLow: "High and low",
        .condition: "Conditions",
        .rainNextHour: "Rain next hour",
        .rainChance: "Chance of rain",
        .uv: "UV index",
        .wind: "Wind and gusts",
        .gusts: "Wind gusts",
        .humidity: "Humidity",
        .dewPoint: "Dew point",
        .pressure: "Pressure",
        .visibility: "Visibility",
        .cloudCover: "Cloud cover",
        .sun: "Sunrise and sunset",
        .moon: "Moon phase",
        .bestHour: "Best hour outside",
        .airQuality: "Air quality",
    ]

    // metric is the weather metric the choice stands for.
    var metric: WeatherMetric { WeatherMetric(rawValue: rawValue) ?? .rainChance }
}

// RingStyle is the circular template picked in the face editor.
enum RingStyle: String, AppEnum, CaseIterable, Sendable {
    case rings, halves, twin, ring, half

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Style"
    static let caseDisplayRepresentations: [RingStyle: DisplayRepresentation] = [
        .rings: "Double ring",
        .halves: "Double half ring",
        .twin: "Side arcs",
        .ring: "Ring",
        .half: "Half ring",
    ]

    // template is the design template the style stands for.
    var template: DesignTemplate { DesignTemplate(rawValue: rawValue) ?? .rings }
}

// GaugeLayout is the rectangular template picked in the face editor.
enum GaugeLayout: String, AppEnum, CaseIterable, Sendable {
    case trio, pair, gaugeText, bars

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Layout"
    static let caseDisplayRepresentations: [GaugeLayout: DisplayRepresentation] = [
        .trio: "Three gauges",
        .pair: "Two half rings",
        .gaugeText: "Gauge and text",
        .bars: "Three bars",
    ]

    // template is the design template the layout stands for.
    var template: DesignTemplate { DesignTemplate(rawValue: rawValue) ?? .trio }
}

// DesignEntity is a named design as the face editor lists it: one made in
// the iPhone app's builder, or a ready-made one.
struct DesignEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Design"
    static let defaultQuery = DesignQuery()

    // id is the design's stable key.
    let id: String
    // name is the design's name.
    let name: String
    // about says what it shows.
    let about: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(about)")
    }

    // init wraps a design.
    init(_ d: SavedDesign) {
        id = d.id
        name = d.name
        about = d.isPreset ? d.design.template.title : "Yours, \(d.design.template.title.lowercased())"
    }
}

// DesignQuery finds designs by id for the face editor.
struct DesignQuery: EntityQuery {
    // entities returns the designs still known for the ids.
    func entities(for identifiers: [String]) async throws -> [DesignEntity] {
        identifiers.compactMap { DesignStore.find($0).map(DesignEntity.init) }
    }

    // suggestedEntities lists every design.
    func suggestedEntities() async throws -> [DesignEntity] {
        (DesignStore.saved() + DesignPresets.all).map(DesignEntity.init)
    }
}

// CircularDesigns lists the designs a circular slot can pick.
struct CircularDesigns: DynamicOptionsProvider {
    // results are the person's circular designs, then the presets.
    func results() async throws -> [DesignEntity] { DesignStore.all(for: .circular).map(DesignEntity.init) }
}

// CornerDesigns lists the designs a corner slot can pick.
struct CornerDesigns: DynamicOptionsProvider {
    // results are the person's corner designs, then the presets.
    func results() async throws -> [DesignEntity] { DesignStore.all(for: .corner).map(DesignEntity.init) }
}

// RectangularDesigns lists the designs a rectangular slot can pick.
struct RectangularDesigns: DynamicOptionsProvider {
    // results are the person's rectangular designs, then the presets.
    func results() async throws -> [DesignEntity] { DesignStore.all(for: .rectangular).map(DesignEntity.init) }
}

// InlineDesigns lists the designs an inline slot can pick.
struct InlineDesigns: DynamicOptionsProvider {
    // results are the person's inline designs, then the presets.
    func results() async throws -> [DesignEntity] { DesignStore.all(for: .inline).map(DesignEntity.init) }
}

// DesignIntent is what the person picks for a design complication: a saved
// design, or, with none picked, the slots set in the face editor itself.
protocol DesignIntent: WidgetConfigurationIntent {
    // family is the complication shape the intent configures.
    static var family: DesignFamily { get }
    // kind is the widget kind.
    static var kind: String { get }
    // name is the widget's name in the complication picker.
    static var name: String { get }
    // about is the picker's description.
    static var about: String { get }
    // saved is the saved design picked, nil to use the slots.
    var saved: DesignEntity? { get set }
    // own is the design the intent's slots describe.
    var own: Design { get }
    init()
}

extension DesignIntent {
    // design is what the complication draws: the saved design while it still
    // exists and suits the shape, else the slots.
    var design: Design {
        guard let saved, let found = DesignStore.find(saved.id),
              found.design.template.family == Self.family else { return own.fitted }
        return found.design.fitted
    }

    // picking returns the intent with a saved design picked, for the presets.
    static func picking(_ d: SavedDesign) -> Self {
        var intent = Self()
        intent.saved = DesignEntity(d)
        return intent
    }

    // widgetFamily is the WidgetKit family for the intent's shape.
    static var widgetFamily: WidgetFamily {
        switch family {
        case .circular: .accessoryCircular
        case .corner: .accessoryCorner
        case .rectangular: .accessoryRectangular
        case .inline: .accessoryInline
        }
    }
}

// RingIntent configures the circular design complication.
struct RingIntent: DesignIntent {
    static let title: LocalizedStringResource = "Skua ring"
    static let description = IntentDescription("Pick a saved design, or set the rings and the middle value.")
    static let family = DesignFamily.circular
    static let kind = WatchKinds.ring
    static let name = "Skua ring"
    static let about = "Rings you set up: a value in the middle and a gauge or two around it."

    // saved is the saved design picked, nil to use the slots below.
    @Parameter(title: "Saved design", optionsProvider: CircularDesigns())
    var saved: DesignEntity?

    // style is the ring template.
    @Parameter(title: "Style", default: .halves)
    var style: RingStyle

    // outer is the outer ring, the left arc, or the only ring.
    @Parameter(title: "Outer ring", default: .humidity)
    var outer: RingChoice

    // inner is the inner ring or the right arc.
    @Parameter(title: "Inner ring", default: .uv)
    var inner: RingChoice

    // middle is the value in the middle.
    @Parameter(title: "Middle value", default: .rainChance)
    var middle: ValueChoice

    static var parameterSummary: some ParameterSummary {
        When(\.$saved, .hasAnyValue) {
            Summary {
                \.$saved
            }
        } otherwise: {
            Summary {
                \.$saved
                \.$style
                \.$outer
                \.$inner
                \.$middle
            }
        }
    }

    init() {}

    var own: Design {
        let t = style.template
        return t.slots.count == 3 ? Design(t, [outer.metric, inner.metric, middle.metric]) : Design(t, [outer.metric, middle.metric])
    }
}

// CornerGaugeIntent configures the corner design complication.
struct CornerGaugeIntent: DesignIntent {
    static let title: LocalizedStringResource = "Skua corner gauge"
    static let description = IntentDescription("Pick a saved design, or the value the gauge shows.")
    static let family = DesignFamily.corner
    static let kind = WatchKinds.cornerGauge
    static let name = "Skua corner gauge"
    static let about = "A value in the corner with its gauge curved along the edge."

    // saved is the saved design picked, nil to use the gauge below.
    @Parameter(title: "Saved design", optionsProvider: CornerDesigns())
    var saved: DesignEntity?

    // gauge is the value on the gauge.
    @Parameter(title: "Gauge", default: .rainChance)
    var gauge: RingChoice

    static var parameterSummary: some ParameterSummary {
        When(\.$saved, .hasAnyValue) {
            Summary {
                \.$saved
            }
        } otherwise: {
            Summary {
                \.$saved
                \.$gauge
            }
        }
    }

    init() {}

    var own: Design { Design(.cornerGauge, [gauge.metric]) }
}

// GaugesIntent configures the rectangular design complication.
struct GaugesIntent: DesignIntent {
    static let title: LocalizedStringResource = "Skua gauges"
    static let description = IntentDescription("Pick a saved design, or set the layout and each gauge.")
    static let family = DesignFamily.rectangular
    static let kind = WatchKinds.gauges
    static let name = "Skua gauges"
    static let about = "Gauges you set up: three in a row, two wide ones, bars, or one with text."

    // saved is the saved design picked, nil to use the slots below.
    @Parameter(title: "Saved design", optionsProvider: RectangularDesigns())
    var saved: DesignEntity?

    // layout is the gauge template.
    @Parameter(title: "Layout", default: .trio)
    var layout: GaugeLayout

    // first is the first gauge.
    @Parameter(title: "First gauge", default: .rainChance)
    var first: RingChoice

    // second is the second gauge.
    @Parameter(title: "Second gauge", default: .humidity)
    var second: RingChoice

    // third is the third gauge.
    @Parameter(title: "Third gauge", default: .uv)
    var third: RingChoice

    // text is the line of text beside a single gauge.
    @Parameter(title: "Text line", default: .temperature)
    var text: ValueChoice

    static var parameterSummary: some ParameterSummary {
        When(\.$saved, .hasAnyValue) {
            Summary {
                \.$saved
            }
        } otherwise: {
            Summary {
                \.$saved
                \.$layout
                \.$first
                \.$second
                \.$third
                \.$text
            }
        }
    }

    init() {}

    var own: Design {
        switch layout {
        case .trio, .bars: Design(layout.template, [first.metric, second.metric, third.metric])
        case .pair: Design(.pair, [first.metric, second.metric])
        case .gaugeText: Design(.gaugeText, [first.metric, text.metric])
        }
    }
}

// LineIntent configures the inline design complication.
struct LineIntent: DesignIntent {
    static let title: LocalizedStringResource = "Skua line"
    static let description = IntentDescription("Pick a saved design, or the two values on the line.")
    static let family = DesignFamily.inline
    static let kind = WatchKinds.line
    static let name = "Skua line"
    static let about = "Two values you pick, on the face's line of text."

    // saved is the saved design picked, nil to use the values below.
    @Parameter(title: "Saved design", optionsProvider: InlineDesigns())
    var saved: DesignEntity?

    // first is the first value.
    @Parameter(title: "First value", default: .rainChance)
    var first: ValueChoice

    // second is the second value.
    @Parameter(title: "Second value", default: .humidity)
    var second: ValueChoice

    static var parameterSummary: some ParameterSummary {
        When(\.$saved, .hasAnyValue) {
            Summary {
                \.$saved
            }
        } otherwise: {
            Summary {
                \.$saved
                \.$first
                \.$second
            }
        }
    }

    init() {}

    var own: Design { Design(.line, [first.metric, second.metric]) }
}

// DesignEntry is one moment of a design complication.
struct DesignEntry: TimelineEntry {
    // date is when the entry shows.
    let date: Date
    // stored is the cached forecast, nil before the first fetch.
    let stored: WatchCache.Stored?
    // design is what to draw.
    let design: Design

    // skua is the entry the shared views take.
    var skua: SkuaEntry { SkuaEntry(date: date, stored: stored) }
}

// DesignProvider builds a design complication's timeline from the shared
// cache, on the same entries and reload times as every other complication.
struct DesignProvider<I: DesignIntent>: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DesignEntry {
        DesignEntry(date: Date(), stored: nil, design: I().own)
    }

    func snapshot(for configuration: I, in context: Context) async -> DesignEntry {
        Theme.reload()
        return DesignEntry(date: Date(), stored: SkuaTimeline.cached(), design: configuration.design)
    }

    func timeline(for configuration: I, in context: Context) async -> Timeline<DesignEntry> {
        Theme.reload()
        let stored = await SkuaTimeline.load()
        let design = configuration.design
        let now = Date()
        return Timeline(
            entries: SkuaTimeline.dates(now: now, fiveMinute: design.countsDown && stored != nil)
                .map { DesignEntry(date: $0, stored: stored, design: design) },
            policy: SkuaTimeline.policy(stored, now: now))
    }

    // recommendations are the designs the complication picker lists where
    // the face has no editor: the person's own for this shape, then the
    // presets. From watchOS 26 the face editor edits the choices, which an
    // empty list turns on, and the same designs appear under Saved design.
    func recommendations() -> [AppIntentRecommendation<I>] {
        if #available(watchOS 26, *) { return [] }
        return DesignStore.all(for: I.family).map { AppIntentRecommendation(intent: I.picking($0), description: $0.name) }
    }

    // relevance raises each rectangular design on a face or in the stack
    // over the moments its own values matter, read from the forecast.
    func relevance() async -> WidgetRelevance<I> {
        guard I.family == .rectangular, let stored = WatchCache.load(),
              let infos = try? await WidgetCenter.shared.currentConfigurations() else { return WidgetRelevance([]) }
        if let zone = TimeZone(identifier: stored.zone) { PlaceClock.zone = zone }
        let now = Date()
        var out: [WidgetRelevanceAttribute<I>] = []
        for info in infos where info.kind == I.kind {
            guard let intent = info.widgetConfigurationIntent(of: I.self) else { continue }
            for span in intent.design.moments(stored.forecast, now: now) {
                out.append(WidgetRelevanceAttribute(configuration: intent, context: .date(from: span.start, to: span.end)))
            }
        }
        return WidgetRelevance(out)
    }
}

// DesignWidget is a design complication for one shape.
struct DesignWidget<I: DesignIntent>: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: I.kind, intent: I.self, provider: DesignProvider<I>()) { entry in
            DesignComplicationView(design: entry.design, entry: entry.skua)
                .widgetURL(WatchRoute.url(WatchRoute.target(for: entry.design)))
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(I.name)
        .description(I.about)
        .supportedFamilies([I.widgetFamily])
    }
}

// DesignComplicationView draws a design in a complication slot. The circle
// and the rectangle draw themselves. A corner hands its gauge to the face to
// curve, a circle adds a line for faces with a bezel, and the inline slot
// shortens its text to fit.
struct DesignComplicationView: View {
    // design is what to draw.
    let design: Design
    // entry is the moment drawn.
    let entry: SkuaEntry

    var body: some View {
        SlotReader { slot in
            if let fc = entry.fc {
                let stale = staleNote(fc, at: entry.date)
                switch design.template.family {
                case .circular:
                    if slot.gallery {
                        DesignView(design: design, fc: fc, date: entry.date, look: slot.look)
                    } else {
                        DesignView(design: design, fc: fc, date: entry.date, look: slot.look)
                            .widgetLabel(DesignText.line(Self.unique(design), fc, at: entry.date) ?? "")
                    }
                case .corner:
                    corner(fc, slot: slot, stale: stale)
                case .rectangular:
                    DesignView(design: design, fc: fc, date: entry.date, look: slot.look, stale: stale)
                case .inline:
                    inline(fc, stale: stale)
                }
            } else {
                NoData(family: slot.family)
            }
        }
    }

    // unique are the design's metrics once each, in slot order.
    static func unique(_ design: Design) -> [WeatherMetric] {
        var seen: [WeatherMetric] = []
        for m in design.fitted.slots where !seen.contains(m) { seen.append(m) }
        return seen
    }

    // corner is the value with its gauge curved by the face, or the data's
    // age in the gauge's place once it is old. The gallery draws the curve
    // itself.
    @ViewBuilder
    private func corner(_ fc: Forecast, slot: Slot, stale: String?) -> some View {
        let g = GaugeReader.read(design.metric(0), fc, at: entry.date)
        if slot.gallery {
            DesignView(design: design, fc: fc, date: entry.date, look: slot.look)
        } else {
            let value = Text(g?.value ?? "--")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.6)
                .widgetCurvesContent()
            if let stale {
                value.widgetLabel(stale)
            } else if let g, let fraction = g.fraction {
                value.widgetLabel {
                    Gauge(value: fraction) {
                        Text(g.tag)
                    } currentValueLabel: {
                        Text(g.value)
                    } minimumValueLabel: {
                        Text(g.low)
                    } maximumValueLabel: {
                        Text(g.high)
                    }
                    .tint(Gradient(colors: g.stops))
                }
            } else {
                value.widgetLabel(g?.tag ?? design.metric(0).label)
            }
        }
    }

    // inline is both values on the line, or the first alone where the face
    // has less room.
    private func inline(_ fc: Forecast, stale: String?) -> some View {
        let slots = design.fitted.slots
        let age = stale.map { ", \($0)" } ?? ""
        return ViewThatFits {
            Text((DesignText.line(slots, fc, at: entry.date) ?? "Skua") + age)
            Text((DesignText.line(Array(slots.prefix(1)), fc, at: entry.date) ?? "Skua") + age)
        }
    }
}
