import Foundation
import WidgetKit

// ForecastGate makes the complications share one fetch when the cache runs
// stale, since they all ask at once.
actor ForecastGate {
    // shared is the one gate in the extension.
    static let shared = ForecastGate()
    // inflight is the fetch under way, nil when none is.
    private var inflight: Task<WatchCache.Stored?, Never>?

    // current returns the cached or freshly fetched forecast.
    func current() async -> WatchCache.Stored? {
        if let inflight { return await inflight.value }
        let task = Task { await WatchCache.current() }
        inflight = task
        let got = await task.value
        inflight = nil
        return got
    }
}

// SkuaTimeline builds every complication's timeline from the shared cache:
// an entry now, one each hour for the next twelve, and one every five minutes
// through the hour for the ones that count down to rain. It asks for a
// reload in about 30 minutes, or 15 while rain is near.
enum SkuaTimeline {
    // load reads the shared forecast and sets the place's clock.
    static func load() async -> WatchCache.Stored? {
        let stored = await ForecastGate.shared.current()
        if let zone = stored.flatMap({ TimeZone(identifier: $0.zone) }) { PlaceClock.zone = zone }
        return stored
    }

    // cached reads the shared forecast without fetching and sets the place's
    // clock, for the previews the face editor draws.
    static func cached() -> WatchCache.Stored? {
        let stored = WatchCache.load()
        if let zone = stored.flatMap({ TimeZone(identifier: $0.zone) }) { PlaceClock.zone = zone }
        return stored
    }

    // dates are the timeline's entry times.
    static func dates(now: Date, fiveMinute: Bool) -> [Date] {
        var out = [now]
        if fiveMinute {
            out += (1...12).map { now.addingTimeInterval(Double($0) * 5 * 60) }
        }
        let hourStart = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
        out += (1...12).map { hourStart.addingTimeInterval(Double($0) * 3600) }
        return Array(Set(out)).sorted()
    }

    // policy reloads sooner while rain is within the hour.
    static func policy(_ stored: WatchCache.Stored?, now: Date) -> TimelineReloadPolicy {
        let wet = stored.flatMap { Nowcast.wetWindow($0.forecast, now: now) } != nil
        return .after(now.addingTimeInterval(wet ? 15 * 60 : 30 * 60))
    }

    // relevance raises a widget over its moment, and leaves it quiet when
    // the moment is not coming.
    static func relevance(_ rule: MomentRule?) -> [DateInterval] {
        guard let rule, let stored = WatchCache.load() else { return [] }
        if let zone = TimeZone(identifier: stored.zone) { PlaceClock.zone = zone }
        return rule(stored.forecast, Date()).map { [$0] } ?? []
    }
}
