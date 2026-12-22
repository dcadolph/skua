import Foundation

// WatchPage names a page of the watch app, in the order the pages stack.
enum WatchPage: Int, CaseIterable, Sendable {
    case now = 0
    case rain = 1
    case hours = 2
    case days = 3

    // slug is the page's name in a link, e.g. "rain".
    var slug: String {
        switch self {
        case .now: "now"
        case .rain: "rain"
        case .hours: "hours"
        case .days: "days"
        }
    }
}

// WatchRoute is the rule for where a tap on a complication or a Smart Stack
// widget lands in the watch app, and the links that carry it. A rain link
// names a fallback page, since the rain page only shows while rain falls or
// starts within the hour.
enum WatchRoute {
    // scheme is the links' URL scheme.
    static let scheme = "skua"

    // host marks a link meant for the watch app.
    static let host = "watch"

    // Target is a page to open and the page to open when it is not shown.
    struct Target: Equatable, Sendable {
        // page is the page asked for.
        let page: WatchPage
        // fallback is where the tap lands when the page is not shown.
        let fallback: WatchPage
    }

    // target is where a metric's complication opens: rain on the rain page,
    // values that change through the day on the hours page, the day's range
    // and the sun and moon on the ten days, and the rest, air quality among
    // them, on the now page.
    static func target(for metric: WeatherMetric) -> Target {
        switch metric {
        case .rainNextHour: Target(page: .rain, fallback: .now)
        case .rainChance: Target(page: .rain, fallback: .hours)
        case .temperature, .feelsLike, .uv, .wind, .gusts, .humidity, .dewPoint, .pressure, .cloudCover, .bestHour:
            Target(page: .hours, fallback: .hours)
        case .highLow, .sun, .moon: Target(page: .days, fallback: .days)
        case .condition, .visibility, .bonxie, .airQuality: Target(page: .now, fallback: .now)
        }
    }

    // target is where a design opens: where its first slot's metric opens.
    static func target(for design: Design) -> Target {
        target(for: design.metric(0))
    }

    // url is the link for a target, e.g. skua://watch/rain?else=hours.
    static func url(_ t: Target) -> URL {
        var c = URLComponents()
        c.scheme = scheme
        c.host = host
        c.path = "/" + t.page.slug
        if t.fallback != t.page { c.queryItems = [URLQueryItem(name: "else", value: t.fallback.slug)] }
        return c.url ?? URL(string: "\(scheme)://\(host)")!
    }

    // url is the link for a metric's complication.
    static func url(for metric: WeatherMetric) -> URL { url(target(for: metric)) }

    // parse reads a link back into its target, nil when it is not a watch
    // link or names no known page.
    static func parse(_ url: URL) -> Target? {
        guard url.scheme == scheme, url.host == host else { return nil }
        let slug = url.pathComponents.last { $0 != "/" } ?? ""
        guard let page = WatchPage.allCases.first(where: { $0.slug == slug }) else { return nil }
        let other = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "else" }?.value
        let fallback = WatchPage.allCases.first { $0.slug == other } ?? page
        return Target(page: page, fallback: fallback)
    }

    // landing is the page a target opens on, given whether the rain page is
    // shown right now.
    static func landing(_ t: Target, rainShown: Bool) -> WatchPage {
        t.page == .rain && !rainShown ? (t.fallback == .rain ? .now : t.fallback) : t.page
    }
}
