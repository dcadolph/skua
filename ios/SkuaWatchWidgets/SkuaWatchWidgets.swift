import RelevanceKit
import SwiftUI
import WidgetKit

// SkuaWatchWidgets holds the watch's complications and Smart Stack widgets:
// the custom one the person sets up, the ready-made ones beside it, and the
// design complications built from rings, gauges, and bars.
@main
struct SkuaWatchWidgets: WidgetBundle {
    var body: some Widget {
        CustomComplication()
        Ready<NowSpec>()
        Ready<RainSpec>()
        Ready<TempChartSpec>()
        Ready<RainChanceSpec>()
        Ready<SunSpec>()
        Ready<HighLowSpec>()
        MoreWidgets().body
    }
}

// MoreWidgets is the second half of the set, since a bundle's body holds at
// most ten.
struct MoreWidgets: WidgetBundle {
    var body: some Widget {
        Ready<FeelsSpec>()
        Ready<UVSpec>()
        Ready<WindSpec>()
        Ready<HumiditySpec>()
        Ready<MoonSpec>()
        Ready<BestSpec>()
        Ready<BonxieSpec>()
        RainStackWidget()
        DesignWidgets().body
        AirWidgets().body
    }
}

// AirWidgets are the air quality complications, read from what the iPhone
// sends with the forecast.
struct AirWidgets: WidgetBundle {
    var body: some Widget {
        Ready<AirSpec>()
    }
}

// DesignWidgets are the complications that draw a design: one for each
// shape, each set up in the face editor or from a saved design.
struct DesignWidgets: WidgetBundle {
    var body: some Widget {
        DesignWidget<RingIntent>()
        DesignWidget<CornerGaugeIntent>()
        DesignWidget<GaugesIntent>()
        DesignWidget<LineIntent>()
    }
}

// SkuaProvider serves a ready-made complication.
struct SkuaProvider: TimelineProvider {
    // fiveMinute adds the five-minute entries through the hour.
    let fiveMinute: Bool
    // moment is when the widget rises in the Smart Stack, nil for never.
    let moment: MomentRule?

    func placeholder(in context: Context) -> SkuaEntry {
        SkuaEntry(date: Date(), stored: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (SkuaEntry) -> Void) {
        Theme.reload()
        completion(SkuaEntry(date: Date(), stored: SkuaTimeline.cached()))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<SkuaEntry>) -> Void) {
        Theme.reload()
        let fiveMinute = fiveMinute
        Task {
            let stored = await SkuaTimeline.load()
            let now = Date()
            completion(Timeline(
                entries: SkuaTimeline.dates(now: now, fiveMinute: fiveMinute && stored != nil)
                    .map { SkuaEntry(date: $0, stored: stored) },
                policy: SkuaTimeline.policy(stored, now: now)))
        }
    }

    // relevance raises the widget over its moment, read from the forecast.
    func relevance() async -> WidgetRelevance<Void> {
        WidgetRelevance(SkuaTimeline.relevance(moment).map {
            WidgetRelevanceAttribute(context: .date(from: $0.start, to: $0.end))
        })
    }
}

// Ready is a ready-made complication built from its spec.
struct Ready<Spec: ReadySpec>: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Spec.kind, provider: SkuaProvider(fiveMinute: Spec.fiveMinute, moment: Spec.moment)) { entry in
            Spec.view(entry)
                .widgetURL(WatchRoute.url(Spec.route))
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(Spec.name)
        .description(Spec.about)
        .supportedFamilies(Spec.families)
    }
}

// RainStackWidget is the rain widget for the Smart Stack. It rises from a
// quarter hour before rain until it stops.
struct RainStackWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchKinds.rainStack,
                            provider: SkuaProvider(fiveMinute: true, moment: WatchMoments.rainSoon)) { entry in
            MetricView(entry: entry, metrics: [.rainNextHour], layout: .chart)
                .widgetURL(WatchRoute.url(for: .rainNextHour))
                .containerBackground(Theme.rain.opacity(0.3).gradient, for: .widget)
        }
        .configurationDisplayName("Rain soon")
        .description("Rises in the Smart Stack when rain is within the hour.")
        .supportedFamilies([.accessoryRectangular])
    }
}
