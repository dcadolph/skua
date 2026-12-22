import SwiftUI
import WidgetKit

// MomentRule finds the stretch of time a widget rises in the Smart Stack for.
typealias MomentRule = @Sendable (Forecast, Date) -> DateInterval?

// allFamilies are the four watch complication families.
let allFamilies: [WidgetFamily] = [.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline]

// ReadySpec describes one ready-made complication: its kind, its name and
// description in the picker, the families it is designed for, its Smart
// Stack moment, and its view.
protocol ReadySpec {
    associatedtype Content: View
    // kind is the widget kind.
    static var kind: String { get }
    // name is the name in the complication picker.
    static var name: String { get }
    // about is the picker's description.
    static var about: String { get }
    // families are the shapes it is designed for.
    static var families: [WidgetFamily] { get }
    // fiveMinute adds the five-minute entries for a rain countdown.
    static var fiveMinute: Bool { get }
    // moment is when it rises in the Smart Stack, nil for never.
    static var moment: MomentRule? { get }
    // route is the watch app page a tap opens.
    static var route: WatchRoute.Target { get }
    // view draws an entry.
    static func view(_ entry: SkuaEntry) -> Content
}

extension ReadySpec {
    static var families: [WidgetFamily] { allFamilies }
    static var fiveMinute: Bool { false }
    static var moment: MomentRule? { nil }
    static var route: WatchRoute.Target { WatchRoute.Target(page: .now, fallback: .now) }
}

// MetricSpec is a ready-made complication the metric view draws.
protocol MetricSpec: ReadySpec where Content == MetricView {
    // metric is the value shown.
    static var metric: WeatherMetric { get }
    // layout is the rectangle's layout.
    static var layout: RectLayout { get }
}

extension MetricSpec {
    static var layout: RectLayout { .big }
    static var route: WatchRoute.Target { WatchRoute.target(for: metric) }

    // view draws the metric.
    static func view(_ entry: SkuaEntry) -> MetricView {
        MetricView(entry: entry, metrics: [metric], layout: layout)
    }
}

// NowSpec is place and conditions.
enum NowSpec: ReadySpec {
    static let kind = WatchKinds.now
    static let name = "Place and conditions"
    static let about = "The temperature and the sky where you are."
    static func view(_ entry: SkuaEntry) -> NowComplicationView { NowComplicationView(entry: entry) }
}

// RainSpec counts down to rain in the next hour.
enum RainSpec: MetricSpec {
    static let kind = WatchKinds.rain
    static let name = "Rain next hour"
    static let about = "Counts down to rain starting or stopping in the next hour."
    static let metric = WeatherMetric.rainNextHour
    static let layout = RectLayout.chart
    static let fiveMinute = true
    static let moment: MomentRule? = WatchMoments.rainSoon
}

// TempChartSpec is the hourly temperature chart.
enum TempChartSpec: MetricSpec {
    static let kind = WatchKinds.tempChart
    static let name = "Hourly temperature"
    static let about = "The temperature over the next twelve hours."
    static let metric = WeatherMetric.temperature
    static let layout = RectLayout.chart
    static let families: [WidgetFamily] = [.accessoryRectangular]
    static let moment: MomentRule? = WatchMoments.freezeTonight
}

// RainChanceSpec is the chance of rain.
enum RainChanceSpec: MetricSpec {
    static let kind = WatchKinds.rainChance
    static let name = "Chance of rain"
    static let about = "The chance of rain each hour ahead."
    static let metric = WeatherMetric.rainChance
    static let layout = RectLayout.chart
    static let families: [WidgetFamily] = [.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline]
}

// SunSpec is sunrise and sunset.
enum SunSpec: ReadySpec {
    static let kind = WatchKinds.sun
    static let name = "Sunrise and sunset"
    static let about = "The sun's path today and the next sunrise or sunset."
    static let moment: MomentRule? = WatchMoments.sunsetSoon
    static let route = WatchRoute.target(for: .sun)
    static func view(_ entry: SkuaEntry) -> SunView { SunView(entry: entry) }
}

// HighLowSpec is the day's high and low.
enum HighLowSpec: MetricSpec {
    static let kind = WatchKinds.highLow
    static let name = "High and low"
    static let about = "Where now sits between today's low and high."
    static let metric = WeatherMetric.highLow
    static let families: [WidgetFamily] = [.accessoryCircular, .accessoryCorner, .accessoryInline]
    static let moment: MomentRule? = WatchMoments.freezeTonight
}

// FeelsSpec is the feels-like temperature.
enum FeelsSpec: MetricSpec {
    static let kind = WatchKinds.feels
    static let name = "Feels like"
    static let about = "The temperature it feels like."
    static let metric = WeatherMetric.feelsLike
    static let families: [WidgetFamily] = [.accessoryCircular, .accessoryCorner, .accessoryInline]
}

// UVSpec is the UV index.
enum UVSpec: MetricSpec {
    static let kind = WatchKinds.uv
    static let name = "UV index"
    static let about = "The UV index now and today's peak."
    static let metric = WeatherMetric.uv
    static let moment: MomentRule? = WatchMoments.uvHigh
}

// AirSpec is the air quality index the iPhone sends with the forecast.
enum AirSpec: MetricSpec {
    static let kind = WatchKinds.air
    static let name = "Air quality"
    static let about = "The US air quality index and its category, from your iPhone."
    static let metric = WeatherMetric.airQuality
    static let moment: MomentRule? = WatchMoments.airUnhealthy
}

// WindSpec is the wind.
enum WindSpec: MetricSpec {
    static let kind = WatchKinds.wind
    static let name = "Wind"
    static let about = "Wind speed, direction, and gusts."
    static let metric = WeatherMetric.wind
}

// HumiditySpec is the humidity.
enum HumiditySpec: MetricSpec {
    static let kind = WatchKinds.humidity
    static let name = "Humidity"
    static let about = "Humidity and the dew point."
    static let metric = WeatherMetric.humidity
    static let families: [WidgetFamily] = [.accessoryCircular, .accessoryCorner, .accessoryInline]
}

// MoonSpec is the moon phase.
enum MoonSpec: MetricSpec {
    static let kind = WatchKinds.moon
    static let name = "Moon phase"
    static let about = "Tonight's moon and how much of it is lit."
    static let metric = WeatherMetric.moon
}

// BestSpec is the best hour outside.
enum BestSpec: MetricSpec {
    static let kind = WatchKinds.best
    static let name = "Best hour"
    static let about = "The most comfortable daylight hour still ahead."
    static let metric = WeatherMetric.bestHour
}

// BonxieSpec is Bonxie dressed for the hour.
enum BonxieSpec: MetricSpec {
    static let kind = WatchKinds.bonxie
    static let name = "Bonxie"
    static let about = "Bonxie dressed for the hour."
    static let metric = WeatherMetric.bonxie
    static let families: [WidgetFamily] = [.accessoryCircular, .accessoryRectangular]
}
