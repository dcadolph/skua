import AppIntents
import SwiftUI
import WidgetKit

extension WeatherMetric: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Weather value"
    static let caseDisplayRepresentations: [WeatherMetric: DisplayRepresentation] = [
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
        .bonxie: "Bonxie",
        .airQuality: "Air quality",
    ]
}

extension RectLayout: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Layout"
    static let caseDisplayRepresentations: [RectLayout: DisplayRepresentation] = [
        .big: "One big value",
        .chart: "Value and chart",
        .trio: "Three values",
    ]
}

// CustomIntent is what the person picks for the custom complication: the
// value, and for the rectangle, the layout and the other two values of a
// trio.
struct CustomIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Skua"
    static let description = IntentDescription("Pick the weather value and the layout.")

    // metric is the value shown, the first of a trio.
    @Parameter(title: "Show", default: .temperature)
    var metric: WeatherMetric

    // layout is the rectangle's layout.
    @Parameter(title: "Layout", default: .big)
    var layout: RectLayout

    // second is a trio's middle value.
    @Parameter(title: "Second value", default: .rainChance)
    var second: WeatherMetric

    // third is a trio's last value.
    @Parameter(title: "Third value", default: .wind)
    var third: WeatherMetric

    static var parameterSummary: some ParameterSummary {
        When(\.$layout, .equalTo, .trio) {
            Summary {
                \.$metric
                \.$layout
                \.$second
                \.$third
            }
        } otherwise: {
            Summary {
                \.$metric
                \.$layout
            }
        }
    }

    init() {}

    // init sets every choice, for the presets.
    init(_ metric: WeatherMetric, _ layout: RectLayout = .big, _ second: WeatherMetric = .rainChance,
         _ third: WeatherMetric = .wind) {
        self.metric = metric
        self.layout = layout
        self.second = second
        self.third = third
    }

    // metrics are the values the view draws, in order.
    var metrics: [WeatherMetric] { layout == .trio ? [metric, second, third] : [metric] }

    // fiveMinute reports a choice that counts down to rain.
    var fiveMinute: Bool { metrics.contains(.rainNextHour) }
}

// CustomEntry is one moment of the custom complication with its choices.
struct CustomEntry: TimelineEntry {
    // date is when the entry shows.
    let date: Date
    // stored is the cached forecast, nil before the first fetch.
    let stored: WatchCache.Stored?
    // intent is what the person picked.
    let intent: CustomIntent

    // skua is the entry the shared views take.
    var skua: SkuaEntry { SkuaEntry(date: date, stored: stored) }
}

// CustomProvider builds the custom complication's timeline from the shared
// cache, like the ready-made ones.
struct CustomProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CustomEntry {
        CustomEntry(date: Date(), stored: nil, intent: CustomIntent())
    }

    func snapshot(for configuration: CustomIntent, in context: Context) async -> CustomEntry {
        Theme.reload()
        return CustomEntry(date: Date(), stored: SkuaTimeline.cached(), intent: configuration)
    }

    func timeline(for configuration: CustomIntent, in context: Context) async -> Timeline<CustomEntry> {
        Theme.reload()
        let stored = await SkuaTimeline.load()
        let now = Date()
        return Timeline(
            entries: SkuaTimeline.dates(now: now, fiveMinute: configuration.fiveMinute && stored != nil)
                .map { CustomEntry(date: $0, stored: stored, intent: configuration) },
            policy: SkuaTimeline.policy(stored, now: now))
    }

    // recommendations are the presets the complication picker lists. From
    // watchOS 26 the face editor edits the choices directly, which an empty
    // list turns on. Before it, the picker offers these presets, which cover
    // what the ready-made complications do not.
    func recommendations() -> [AppIntentRecommendation<CustomIntent>] {
        if #available(watchOS 26, *) { return [] }
        return Self.presets.map { AppIntentRecommendation(intent: $0.1, description: $0.0) }
    }

    // presets are the picker's custom presets for faces without an editor.
    static let presets: [(String, CustomIntent)] = [
        ("Conditions", CustomIntent(.condition)),
        ("Temperature, rain, wind", CustomIntent(.temperature, .trio, .rainChance, .wind)),
        ("UV, humidity, wind", CustomIntent(.uv, .trio, .humidity, .wind)),
        ("Feels like, dew point, pressure", CustomIntent(.feelsLike, .trio, .dewPoint, .pressure)),
        ("Pressure", CustomIntent(.pressure, .chart)),
        ("Dew point", CustomIntent(.dewPoint, .chart)),
        ("Wind chart", CustomIntent(.wind, .chart)),
        ("UV chart", CustomIntent(.uv, .chart)),
        ("Humidity chart", CustomIntent(.humidity, .chart)),
        ("Feels like chart", CustomIntent(.feelsLike, .chart)),
        ("Cloud cover", CustomIntent(.cloudCover, .chart)),
        ("Visibility", CustomIntent(.visibility)),
    ]
}

// CustomComplication is the complication the person sets up: any value the
// forecast carries, in any family, with a choice of layout in the rectangle.
struct CustomComplication: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WatchKinds.custom, intent: CustomIntent.self, provider: CustomProvider()) { entry in
            MetricView(entry: entry.skua, metrics: entry.intent.metrics, layout: entry.intent.layout)
                .widgetURL(WatchRoute.url(for: entry.intent.metric))
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Skua custom")
        .description("Pick the weather value and how it is laid out.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}
