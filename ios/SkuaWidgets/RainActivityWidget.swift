#if os(iOS)
import ActivityKit
import SwiftUI
import WidgetKit

// RainActivityWidget draws the rain countdown Live Activity on the Lock
// Screen, in the Dynamic Island, and, from iOS 18, in the small size the
// watch Smart Stack mirrors.
struct RainActivityWidget: Widget {
    var body: some WidgetConfiguration {
        let config = ActivityConfiguration(for: RainActivityAttributes.self) { context in
            RainActivityBody(place: context.attributes.place, state: context.state, stale: context.isStale)
                .activityBackgroundTint(Color(red: 0.06, green: 0.08, blue: 0.13).opacity(0.92))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(AppLink.radar.url)
        } dynamicIsland: { context in
            let s = context.state
            let stale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { RainIslandParts.expandedLeading(s) }
                DynamicIslandExpandedRegion(.trailing) { RainIslandParts.expandedTrailing(s, stale: stale) }
                DynamicIslandExpandedRegion(.bottom) {
                    RainIslandParts.expandedBottom(s, place: context.attributes.place, stale: stale)
                }
            } compactLeading: {
                RainIslandParts.leading(s)
            } compactTrailing: {
                RainIslandParts.trailing(s, stale: stale)
            } minimal: {
                RainIslandParts.minimal(s)
            }
            .widgetURL(AppLink.radar.url)
            .keylineTint(Theme.rain)
        }
        if #available(iOS 18.0, *) {
            return config.supplementalActivityFamilies([.small, .medium])
        }
        return config
    }
}

// RainActivityBody picks the Lock Screen layout or the small one by the
// size the system asks for.
struct RainActivityBody: View {
    // place is the place's name.
    let place: String
    // state is the countdown shown.
    let state: RainActivity.State
    // stale reports whether the target has passed with no fresh forecast.
    let stale: Bool

    var body: some View {
        if #available(iOS 18.0, *) {
            RainActivityFamilyBody(place: place, state: state, stale: stale)
        } else {
            RainLockView(place: place, state: state, stale: stale)
        }
    }
}

// RainActivityFamilyBody reads the activity family, which exists from iOS 18.
@available(iOS 18.0, *)
struct RainActivityFamilyBody: View {
    // place is the place's name.
    let place: String
    // state is the countdown shown.
    let state: RainActivity.State
    // stale reports whether the target has passed with no fresh forecast.
    let stale: Bool
    @Environment(\.activityFamily) private var family

    var body: some View {
        switch family {
        case .small: RainSmallView(state: state, stale: stale)
        default: RainLockView(place: place, state: state, stale: stale)
        }
    }
}
#endif
