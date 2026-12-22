import SwiftUI
import WidgetKit

// SkuaWidgetBundle is the widget extension entry point.
@main
struct SkuaWidgetBundle: WidgetBundle {
    var body: some Widget {
        ForecastWidget()
        FlightPlanWidget()
        PhoneDesignWidget<RingsIntent>()
        PhoneDesignWidget<GaugesIntent>()
        #if os(iOS)
        PhoneDesignWidget<LineIntent>()
        RainActivityWidget()
        if #available(iOS 18.0, *) {
            RadarControl()
            NowControl()
        }
        #endif
    }
}
