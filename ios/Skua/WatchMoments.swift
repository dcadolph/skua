import Foundation

// WatchMoments finds the stretches of time when a watch widget matters enough
// to rise in the Smart Stack. Each reads the forecast alone and returns nil
// when its moment is not coming, so a widget is never raised on a guess.
enum WatchMoments {
    // rainLead is how long before rain starts the rain widget rises.
    static let rainLead: TimeInterval = 15 * 60

    // sunsetLead is how long before sunset the sun widget rises.
    static let sunsetLead: TimeInterval = 60 * 60

    // freezeLead is how long before the first freezing hour the freeze
    // moment opens, though never before sunset draws near.
    static let freezeLead: TimeInterval = 6 * 3600

    // freezeReach is how far ahead a freeze counts as tonight's.
    static let freezeReach: TimeInterval = 18 * 3600

    // rainSoon runs from a quarter hour before rain starts until it stops,
    // nil when the next hour is dry or has no nowcast.
    static func rainSoon(_ fc: Forecast, now: Date) -> DateInterval? {
        guard let wet = Nowcast.wetWindow(fc, now: now) else { return nil }
        let from = max(now, wet.start.addingTimeInterval(-rainLead))
        return DateInterval(start: from, end: max(from.addingTimeInterval(60), wet.end))
    }

    // uvHigh runs over today's hours, still ahead or under way, whose UV
    // index reaches the WHO high band, from the first to the end of the last.
    static func uvHigh(_ fc: Forecast, now: Date) -> DateInterval? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = PlaceClock.zone
        let high = fc.hourly.filter {
            $0.time.addingTimeInterval(3600) > now && cal.isDate($0.time, inSameDayAs: now)
                && ($0.uvIndex ?? 0).rounded() >= MetricReader.uvHigh
        }
        guard let first = high.first, let last = high.last else { return nil }
        return DateInterval(start: max(now, first.time), end: last.time.addingTimeInterval(3600))
    }

    // airUnhealthy runs for the three hours after an air quality reading
    // that is unhealthy for sensitive groups or worse, while it holds.
    static func airUnhealthy(_ fc: Forecast, now: Date) -> DateInterval? {
        guard let air = AirReads.air(fc, at: now), air.usAqi > 100 else { return nil }
        let end = min(air.time.addingTimeInterval(AirReads.airFreshFor), now.addingTimeInterval(3 * 3600))
        return end > now ? DateInterval(start: now, end: end) : nil
    }

    // sunsetSoon runs over the hour before the next sunset within a day.
    static func sunsetSoon(_ fc: Forecast, now: Date) -> DateInterval? {
        guard let sunset = fc.daily.filter({ $0.sunset > $0.sunrise }).map(\.sunset).filter({ $0 > now }).min(),
              sunset.timeIntervalSince(now) < 86_400 else { return nil }
        return DateInterval(start: max(now, sunset.addingTimeInterval(-sunsetLead)), end: sunset)
    }

    // freezeTonight runs from two hours before the sunset ahead of the first
    // freezing hour, or six hours before that hour, whichever is later, until
    // the hour itself. It needs the air above freezing now and a forecast hour
    // at or below freezing, at night, within eighteen hours, and is nil when
    // no freeze is coming tonight.
    static func freezeTonight(_ fc: Forecast, now: Date) -> DateInterval? {
        guard fc.current.tempC > 0,
              let freeze = fc.hourly.first(where: {
                  $0.time > now && $0.time.timeIntervalSince(now) <= freezeReach && $0.tempC <= 0
              })?.time,
              isNight(freeze, daily: fc.daily) else { return nil }
        let evening = fc.daily.map(\.sunset).filter { $0 <= freeze }.max()
            .map { $0.addingTimeInterval(-2 * 3600) } ?? freeze.addingTimeInterval(-freezeLead)
        let from = max(now, freeze.addingTimeInterval(-freezeLead), evening)
        guard from < freeze else { return nil }
        return DateInterval(start: from, end: freeze)
    }
}
