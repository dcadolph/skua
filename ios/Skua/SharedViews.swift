import CoreLocation
import SwiftUI

// Readout is what the hero shows: the present conditions, or the hour under
// the scrubber.
struct Readout {
    // temp is the temperature in Celsius.
    let temp: Double
    // condition is the sky's label, e.g. "Cloudy".
    let condition: String
    // night reports whether the hour is dark.
    let night: Bool
    // label names the hour, "Now" for the present.
    let label: String
    // precip is the chance of anything falling, in percent.
    let precip: Int
    // falls names what that chance is of, e.g. "rain" or "snow".
    var falls = "rain"
    // cloud is the cloud cover in percent, nil when unknown.
    let cloud: Int?

    // cover is how much of the hero sky cloud hides.
    var cover: SkyCover { SkyCover.from(condition: condition, percent: cloud) }
}

extension Forecast {
    // readout returns the conditions for the scrubbed hour, or the present
    // conditions when nothing is scrubbed.
    func readout(scrub: Int?) -> Readout {
        if let i = scrub, hourly.indices.contains(i) {
            let h = hourly[i]
            return Readout(
                temp: h.tempC, condition: h.condition, night: isNight(h.time, daily: daily),
                label: h.time.placeTime, precip: h.precipProb, falls: h.falls, cloud: h.cloudCover)
        }
        return Readout(
            temp: current.tempC, condition: current.condition, night: !current.isDay,
            label: "Now", precip: daily.first?.precipProb ?? 0, cloud: current.cloudCover)
    }

    // upcomingHours is the index of each hour that has not started yet, up to
    // limit, so the hour already under way never poses as now.
    func upcomingHours(_ limit: Int = 23) -> [Int] {
        let now = Date()
        return Array(hourly.indices.filter { hourly[$0].time > now }.prefix(limit))
    }

    // hasWetHour reports whether now or any of the next 23 hours has a rain
    // chance of at least 20%, the point an hourly strip starts showing it.
    var hasWetHour: Bool {
        (hourly.first?.precipProb ?? 0) >= 20 || upcomingHours().contains { hourly[$0].precipProb >= 20 }
    }

    // dayFraction is the sun's progress from sunrise to sunset now, negative
    // before dawn and above one after dusk so the hero scene shows the moon.
    var dayFraction: Double { dayFraction(at: Date()) }

    // dayFraction(at:) is the sun's progress at a moment, measured against the
    // last sunrise before it, so a selected evening or overnight hour reads as
    // night.
    func dayFraction(at date: Date) -> Double {
        guard let day = daily.last(where: { $0.sunrise <= date }) ?? daily.first else { return 0.5 }
        let span = day.sunset.timeIntervalSince(day.sunrise)
        guard span > 0 else { return -1 }
        return date.timeIntervalSince(day.sunrise) / span
    }
}

// CardView draws one dashboard card from the layout, or nothing when its data
// is missing.
struct CardView: View {
    let comp: ComponentInstance
    let forecast: Forecast
    @ObservedObject var store: WeatherStore
    @ObservedObject var layout: LayoutStore
    @ObservedObject var places: PlacesStore
    @ObservedObject var plans: PlansStore
    @ObservedObject var calendar: CalendarStore

    // hasContent reports whether the card has data to show, so a layout can
    // leave out cards that would draw nothing.
    @MainActor
    static func hasContent(_ kind: String, forecast fc: Forecast, store: WeatherStore) -> Bool {
        switch kind {
        case "nowcast": fc.minutely?.contains { $0.precipMM > 0 } ?? false
        case "moon": fc.moon != nil
        case "sun": fc.daily.first != nil
        case "air": store.air != nil
        case "tides": store.tides.map { $0.available && !$0.events.isEmpty } ?? false
        case "lightning": (store.lightning?.level ?? 0) >= 1
        case "uv": fc.daily.first?.uvIndexMax != nil
        case "aurora": store.aurora != nil
        case "marine": store.marine?.available ?? false
        case "changes": !store.changes.isEmpty
        case "wildlife": store.wildlife != nil || !store.cardNotes.isEmpty
        case "fact": store.fact != nil
        default: true
        }
    }

    var body: some View {
        let fc = forecast
        switch comp.kind {
        case "flight":
            FlightPlanCard(
                forecast: fc, lightning: store.lightning, plans: plans.plans, events: calendar.events,
                notes: store.eventNotes, placeName: store.placeName)
        case "plans":
            PlansCard(
                plans: plans, places: places,
                fallback: store.coordinate
                    ?? CLLocationCoordinate2D(latitude: fc.location.lat, longitude: fc.location.lon))
        case "graph":
            GraphCard(
                hours: Array(fc.hourly.prefix(48)),
                seriesID: comp.config["series"] ?? "temp",
                window: Int(comp.config["window"] ?? "24") ?? 24,
                onSeriesChange: { layout.setConfig(comp.id, key: "series", value: $0) },
                onWindowChange: { layout.setConfig(comp.id, key: "window", value: "\($0)") })
        case "nowcast":
            if let minutely = fc.minutely {
                NowcastCard(minutely: minutely)
            }
        case "gauges":
            GaugesCard(current: fc.current, hours: fc.hourly, today: fc.daily.first)
        case "daily":
            DailyCard(days: Array(fc.daily.prefix(7)), style: comp.config["style"] ?? "bars")
        case "moon":
            if let moon = fc.moon {
                MoonCard(moon: moon)
            }
        case "sun":
            if let today = fc.daily.first {
                SunCard(today: today)
            }
        case "details":
            DetailsCard(current: fc.current, today: fc.daily.first)
        case "air":
            if let air = store.air {
                AirCard(air: air)
            }
        case "tides":
            if let tides = store.tides, tides.available, !tides.events.isEmpty {
                TideCard(tides: tides)
            }
        case "lightning":
            if let lightning = store.lightning, lightning.level >= 1 {
                LightningCard(lightning: lightning)
            }
        case "uv":
            if let uv = fc.daily.first?.uvIndexMax {
                UVCard(uv: uv)
            }
        case "aurora":
            if let aurora = store.aurora {
                AuroraCard(aurora: aurora)
            }
        case "wind":
            WindCard(current: fc.current)
        case "comfort":
            ComfortCard(current: fc.current)
        case "marine":
            if let marine = store.marine, marine.available {
                MarineCard(marine: marine)
            }
        case "changes":
            if !store.changes.isEmpty {
                ChangesCard(changes: store.changes)
            }
        case "wildlife":
            if store.wildlife != nil || !store.cardNotes.isEmpty {
                WildlifeCard(wildlife: store.wildlife, notes: store.cardNotes)
            }
        case "fact":
            if let fact = store.fact {
                FactCard(fact: fact)
            }
        default:
            EmptyView()
        }
    }
}

#if os(iOS)
// HeroFit decides whether the hero's row has room for the temperature beside the
// conditions. It goes by the widest of every hour the scrubber can reach, so the
// layout holds still under the finger.
struct HeroFit {
    // leastScale is the smallest the temperature may shrink to in the row.
    static let leastScale: CGFloat = 0.7
    // gaps is the row's own space: 8 points after the symbol, then 12 on each
    // side of a spacer at least 8 wide.
    static let gaps: CGFloat = 40

    // conditions is every sky's name the hero can show.
    let conditions: Set<String>
    // temps is every temperature it can show, as written.
    let temps: Set<String>
    // feels is the line that says how it feels.
    let feels: String
    // highLow is the day's high and low run together, nil without a day.
    let highLow: String?
    // wind is the wind's line.
    let wind: String
    // symbols is every sky's symbol the hero can show.
    let symbols: Set<String>

    init(_ fc: Forecast) {
        let shown = [fc.readout(scrub: nil)] + fc.upcomingHours().map { fc.readout(scrub: $0) }
        conditions = Set(shown.map(\.condition))
        temps = Set(shown.map { "\(f($0.temp))°" })
        symbols = Set(shown.map { conditionSymbol($0.condition, night: $0.night) })
        feels = "Feels \(f(fc.current.apparentTempC))°"
        highLow = fc.daily.first.map { "\(f($0.highC))°\(f($0.lowC))°" }
        wind = "Wind \(mph(fc.current.windKph)) \(unitSpeed())"
    }

    // longest is the widest condition, which holds the lines' height while the
    // hour changes.
    var longest: String { conditions.max { $0.count < $1.count } ?? "" }

    // needed is the width the row takes with the temperature at its smallest.
    func needed(at textSize: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(textSize))
        func points(_ style: UIFont.TextStyle) -> CGFloat {
            UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
        }
        func width(_ s: String, _ font: UIFont) -> CGFloat {
            ceil((s as NSString).size(withAttributes: [.font: font]).width)
        }
        let big = UIFont.systemFont(ofSize: 80, weight: .semibold)
        let serif = big.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: 80) } ?? big
        let title = UIFont.systemFont(ofSize: points(.subheadline), weight: .bold)
        let small = UIFont.systemFont(ofSize: points(.footnote))
        let bold = UIFont.systemFont(ofSize: points(.footnote), weight: .bold)

        let mark = symbols.compactMap {
            UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 34))?.size.width
        }.max() ?? 0
        let temp = temps.map { width($0, serif) }.max() ?? 0
        var lines = conditions.map { width($0, title) } + [width(feels, small), width(wind, small)]
        // The high and low stand 6 points apart.
        if let highLow { lines.append(width(highLow, bold) + 6) }
        return ceil(mark) + ceil(temp * Self.leastScale) + Self.gaps + (lines.max() ?? 0)
    }

    // under reports whether the conditions go under the temperature, in a hero
    // width points wide inside its margins.
    func under(width: CGFloat, at textSize: DynamicTypeSize) -> Bool {
        !textSize.isAccessibilitySize && needed(at: textSize) > width
    }
}
#endif

// HeroReadout is the white readout laid over the sky scene: temperature,
// conditions, and Bonxie's line. scale grows it for a wide desktop window.
struct HeroReadout: View {
    let readout: Readout
    let forecast: Forecast
    @ObservedObject var store: WeatherStore
    // scrubbing reports whether the readout shows a scrubbed hour.
    let scrubbing: Bool
    var scale: CGFloat = 1
    // longest is the longest condition the hero can show, set when the
    // conditions go under the temperature, and nil when they fit beside it.
    var longest: String?
    @Environment(\.dynamicTypeSize) private var textSize
    // grown is the temperature's size at the reader's text size, before its cap.
    @ScaledMetric(relativeTo: .largeTitle) private var grown: CGFloat = 80

    var body: some View {
        if textSize.isAccessibilitySize {
            column
        } else if let longest {
            stacked(longest)
        } else {
            sideBySide
        }
    }

    // column is the readout at the accessibility text sizes: everything in one
    // column, as tall as it needs, with nothing cut.
    private var column: some View {
        let d = readout
        let now = forecast.current
        return VStack(alignment: .leading, spacing: 10) {
            if scrubbing {
                Text(d.label).font(.footnote.weight(.bold))
            }
            Image(systemName: conditionSymbol(d.condition, night: d.night))
                .font(.system(size: 34))
                .symbolRenderingMode(.multicolor)
            // It is already the biggest thing on the screen, so it grows only a little.
            Text("\(f(d.temp))°")
                .font(.system(size: min(grown, 80 * 1.3), weight: .semibold, design: .serif))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(d.condition).font(.subheadline.weight(.bold))
            if let today = forecast.daily.first {
                Text("\(f(today.highC))°  \(f(today.lowC))°").font(.footnote.weight(.bold))
            }
            Text("Feels \(f(now.apparentTempC))°").font(.footnote)
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Wind")
                    Spacer()
                    unitText("\(mph(now.windKph)) \(unitSpeed())")
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("Wind")
                    unitText("\(mph(now.windKph)) \(unitSpeed())")
                }
            }
            .font(.footnote)
            if let line = store.voice?.line {
                VStack(alignment: .leading, spacing: 10) {
                    portrait
                    words(line)
                }
                .padding(.top, 6)
                // Hidden and not removed, so the card keeps its height under the finger.
                .opacity(scrubbing ? 0 : 1)
            }
        }
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
        .shadow(color: .black.opacity(0.35), radius: 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // stacked is the readout where a row would cut the temperature: the
    // conditions under it, on the left. What scrubbing hides keeps its room, so
    // the card holds its height under the finger.
    private func stacked(_ longest: String) -> some View {
        VStack(alignment: .leading, spacing: 8 * scale) {
            VStack(alignment: .leading, spacing: -6 * scale) {
                hourLabel.opacity(scrubbing ? 1 : 0)
                temperature
            }
            ZStack(alignment: .topLeading) {
                conditions(alignment: .leading, title: longest).hidden().accessibilityHidden(true)
                conditions(alignment: .leading, title: readout.condition)
            }
            .fixedSize(horizontal: false, vertical: true)
            if let line = store.voice?.line {
                HStack(alignment: .top, spacing: 12 * scale) {
                    portrait
                    words(line)
                }
                .padding(.top, 6)
                .opacity(scrubbing ? 0 : 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // hourLabel names the scrubbed hour.
    private var hourLabel: some View {
        Text(readout.label)
            .font(.system(size: 12 * scale, weight: .bold))
            .foregroundStyle(.white)
            .padding(.bottom, 4)
    }

    // temperature is the sky's symbol and the big number.
    private var temperature: some View {
        HStack(alignment: .center, spacing: 8 * scale) {
            Image(systemName: conditionSymbol(readout.condition, night: readout.night))
                .font(.system(size: 34 * scale))
                .symbolRenderingMode(.multicolor)
            Text("\(f(readout.temp))°")
                .font(.system(size: 80 * scale, weight: .semibold, design: .serif))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(scrubbing ? .identity : .numericText())
                .animation(scrubbing ? nil : .snappy(duration: 0.2), value: f(readout.temp))
        }
        .shadow(color: .black.opacity(0.3), radius: 8, y: 2)
    }

    // conditions is the sky's name over how it feels, the high and low, and the wind.
    private func conditions(alignment: HorizontalAlignment, title: String) -> some View {
        VStack(alignment: alignment, spacing: 3 * scale) {
            Text(title)
                .font(scale == 1 ? .subheadline.weight(.bold) : .system(size: 15 * scale, weight: .bold))
                .foregroundStyle(.white)
            Text("Feels \(f(forecast.current.apparentTempC))°")
                .foregroundStyle(.white.opacity(0.85))
            if let today = forecast.daily.first {
                HStack(spacing: 6) {
                    Text("\(f(today.highC))°")
                    Text("\(f(today.lowC))°")
                }
                .foregroundStyle(.white)
                .fontWeight(.bold)
            }
            unitText("Wind \(mph(forecast.current.windKph)) \(unitSpeed())")
                .foregroundStyle(.white.opacity(0.85))
        }
        .font(scale == 1 ? .footnote : .system(size: 13 * scale))
        .shadow(color: .black.opacity(0.35), radius: 4)
    }

    // sideBySide is the readout at every other text size.
    private var sideBySide: some View {
        VStack(alignment: .leading, spacing: 8 * scale) {
            HStack(alignment: .top, spacing: 12 * scale) {
                VStack(alignment: .leading, spacing: -6 * scale) {
                    if scrubbing { hourLabel }
                    temperature
                }
                Spacer()
                conditions(alignment: .trailing, title: readout.condition)
                    // On a narrow phone the temperature shrinks before these words are cut.
                    .layoutPriority(1)
            }

            Spacer(minLength: 8)
            if !scrubbing, let line = store.voice?.line {
                HStack(alignment: .top, spacing: 12 * scale) {
                    portrait
                    words(line)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // portrait is Bonxie's picture for the weather.
    @ViewBuilder
    private var portrait: some View {
        if let art = store.bonxieArt {
            Image(art)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 64 * scale, height: 64 * scale)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
                .accessibilityHidden(true)
        }
    }

    // words is her line, with a correction under it when she has one.
    private func words(_ line: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            unitText(line)
                .font(.system(size: 20 * scale, weight: .regular, design: .serif))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .shadow(color: .black.opacity(0.55), radius: 6, y: 1)
                .textSelection(.enabled)
            if !store.warningActive, let correction = store.correction {
                Text(correction)
                    .font(.system(size: 15 * scale, weight: .regular, design: .serif).italic())
                    .foregroundStyle(.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                    .shadow(color: .black.opacity(0.55), radius: 6, y: 1)
            }
        }
    }
}

// NoConnection says the weather cannot be reached and offers to try again.
struct NoConnection: View {
    // text says what went wrong and when Skua tries again.
    let text: String
    // retry loads the weather.
    let retry: () async -> Void
    // trying is set while a tap's load runs.
    @State private var trying = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button(trying ? "Trying" : "Try now") {
                trying = true
                Task {
                    await retry()
                    trying = false
                }
            }
            .buttonStyle(.bordered)
            .tint(Theme.accent)
            .disabled(trying)
        }
    }
}

// SideRow sets its content side by side, and stacks it at the accessibility text
// sizes, where a row would cut its words or push the page past the screen.
struct SideRow<Content: View>: View {
    // alignment lines the row's items up when they sit side by side.
    var alignment: VerticalAlignment = .center
    // spacing is the gap between items in the row, nil for the system's own.
    var spacing: CGFloat?
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) { content }
        } else {
            HStack(alignment: alignment, spacing: spacing) { content }
        }
    }
}

// statColumns is how many stats share a line: as many as asked up to the default
// text size, no more than two above it, and one at the accessibility sizes.
func statColumns(_ columns: Int, at textSize: DynamicTypeSize) -> Int {
    switch TextLayout(textSize) {
    case .across: columns
    case .rows: min(columns, 2)
    case .stacked: 1
    }
}

// StatLine sets a few stats on one line, and in a grid above the default text
// size, where one line has no room for them.
struct StatLine<Content: View>: View {
    // columns is the most stats that share a line of the grid.
    let columns: Int
    // spacing is the gap between stats on the one line.
    let spacing: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if TextLayout(textSize) == .across {
            HStack(spacing: spacing) { content }
        } else {
            StatGrid(columns: columns, spacing: 12) { content }
        }
    }
}

// StatGrid lays stats out in even columns, fewer as the text grows.
struct StatGrid<Content: View>: View {
    // columns is how many stats share a line up to the default text size.
    let columns: Int
    // spacing is the gap between lines.
    let spacing: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(), alignment: TextLayout(textSize) == .across ? nil : .top),
                count: statColumns(columns, at: textSize)),
            spacing: spacing
        ) { content }
    }
}

// HeroFacts is the tight glanceable row of facts under the hero: rain call,
// next sun event, and how today compares with yesterday.
struct HeroFacts: View {
    let forecast: Forecast
    // onSky brightens the text for a seat over the hero's sky.
    var onSky = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { pills }
            VStack(alignment: .leading, spacing: 6) { pills }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // pills is the rain call, next sun event, and the comparison with yesterday.
    @ViewBuilder
    private var pills: some View {
        let fc = forecast
        if let call = RainCall.make(fc, now: Date()) {
            FactPill(icon: "umbrella.fill", tint: Theme.rain, text: call, onSky: onSky)
        }
        if let sun = sunLine(fc) {
            FactPill(icon: sun.icon, tint: Theme.amber, text: sun.text, onSky: onSky)
        }
        if let y = yesterdayLine(fc) {
            FactPill(icon: "arrow.up.arrow.down", tint: onSky ? .white.opacity(0.7) : Theme.muted, text: y, onSky: onSky)
        }
    }

    // sunLine gives the next sun event's clock time and how long until it.
    private func sunLine(_ fc: Forecast) -> (icon: String, text: String)? {
        let now = Date()
        guard let today = fc.daily.first else { return nil }
        if today.sunrise > now {
            return ("sunrise.fill", "Sunrise \(today.sunrise.placeTime), in \(hm(today.sunrise.timeIntervalSince(now)))")
        }
        if today.sunset > now {
            return ("sunset.fill", "Sunset \(today.sunset.placeTime), in \(hm(today.sunset.timeIntervalSince(now)))")
        }
        if let tomorrow = fc.daily.dropFirst().first {
            return ("sunrise.fill", "Sunrise \(tomorrow.sunrise.placeTime), in \(hm(tomorrow.sunrise.timeIntervalSince(now)))")
        }
        return nil
    }

    // yesterdayLine compares today's high to yesterday's in compact form.
    private func yesterdayLine(_ fc: Forecast) -> String? {
        guard let y = fc.yesterday, let today = fc.daily.first else { return nil }
        let diff = f(today.highC) - f(y.highC)
        if abs(diff) < 2 { return "Like yesterday" }
        return "\(abs(diff))° \(diff > 0 ? "hotter" : "cooler")"
    }

    // hm renders a duration as hours and minutes.
    private func hm(_ interval: TimeInterval) -> String {
        let mins = max(0, Int(interval / 60))
        if mins < 60 { return "\(mins)m" }
        return "\(mins / 60)h \(mins % 60)m"
    }
}

// FactPill is one compact fact chip.
struct FactPill: View {
    let icon: String
    let tint: Color
    let text: String
    // onSky brightens the text and deepens the chip over a bright sky.
    var onSky = false
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = TextLayout(textSize)
        HStack(spacing: 5) {
            Image(systemName: icon)
                .typeFont(size: 10, relativeTo: .caption, weight: .semibold)
                .foregroundStyle(tint)
            Text(text)
                .typeFont(size: 11, relativeTo: .caption, weight: .medium)
                .foregroundStyle(onSky ? .white.opacity(0.9) : Theme.muted)
                .lineLimit(layout == .across ? 1 : nil)
        }
        .padding(.horizontal, layout == .stacked ? 12 : 9)
        .padding(.vertical, layout == .stacked ? 9 : 6)
        .background(Color.black.opacity(onSky ? 0.32 : 0.25), in: layout.chip())
    }
}

// AsOfLine stamps the observation time and data source under the hero facts.
struct AsOfLine: View {
    let forecast: Forecast

    var body: some View {
        Text(line)
            .typeFont(size: 12, relativeTo: .footnote)
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // line is the stamp, with WeatherKit's error and the rain rate in debug
    // builds outside a fixture capture.
    private var line: String {
        let fc = forecast
        let label = fc.source == WeatherKitProvider.source ? "Apple Weather" : "Open-Meteo"
        let time = fc.current.time.placeTime
        var line = "as of \(time) · \(label)"
        #if DEBUG
        guard ShotFixture.dir == nil else { return line }
        // The error's start names it, and the whole of it would stretch the row.
        if label == "Open-Meteo", let err = WeatherKitProvider.lastError {
            line += "\n\(err.prefix(60))"
        }
        line += String(format: " · rain rate %.2f mm/h", fc.current.precipMM)
        #endif
        return line
    }
}

// RadarPane is the animated radar map with its layer toggle, playback, and
// timeline. bottomInset lifts the controls clear of anything floating below.
struct RadarPane: View {
    @ObservedObject var store: WeatherStore
    var bottomInset: CGFloat = 0
    @State private var playing = true
    @State private var frame = 0
    @State private var satellite = false
    @State private var recenter = 0
    @Environment(\.asks) private var asks

    var body: some View {
        ZStack(alignment: .bottom) {
            if let card = asks.place {
                ViewThatFits(in: .vertical) {
                    placeAsk(card)
                    ScrollView { placeAsk(card) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, bottomInset)
            } else if let radar = store.radar, let at = store.coordinate {
                let frames = satellite ? radar.satellite : radar.frames
                RadarMapView(
                    host: radar.host, frames: frames,
                    tileColor: satellite ? "0/0_0" : "2/1_1",
                    center: at,
                    playing: playing,
                    recenterToken: recenter,
                    frameIndex: $frame
                )
                .ignoresSafeArea()
                controls(frames: frames, hasSatellite: !radar.satellite.isEmpty)
            } else {
                ProgressView().tint(Theme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // placeAsk is the place card's short form, in place of the map.
    private func placeAsk(_ card: PlaceCard) -> some View {
        PlaceAskCard(card: card, brief: true)
            .frame(maxWidth: 460)
            .padding(16)
    }

    // controls is the mode toggle, playback, and the timeline over the map.
    private func controls(frames: [RadarFrame], hasSatellite: Bool) -> some View {
        let shown = frames.indices.contains(frame) ? frames[frame] : frames.last
        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                if hasSatellite {
                    Picker("Layer", selection: $satellite) {
                        Text("Radar").tag(false)
                        Text("Satellite").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 190)
                    .onChange(of: satellite) { _ in frame = 0 }
                }
                Spacer()
                Button {
                    recenter += 1
                    Haptics.tick()
                } label: {
                    Image(systemName: "location.fill").foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .help("Recenter on the place")
            }
            RadarPlayRow(shown: shown, playing: $playing)
            RadarTimeline(frames: frames, index: $frame, playing: $playing)
        }
        // The controls float over the map, so their words stop at the biggest
        // size a 320 point screen holds.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 640)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 16)
        .padding(.bottom, 16 + bottomInset)
    }
}

// RadarPlayRow is the radar's play button beside the shown frame's time and
// whether that is past or forecast.
struct RadarPlayRow: View {
    // shown is the frame on the map, nil when there is none.
    let shown: RadarFrame?
    @Binding var playing: Bool

    var body: some View {
        HStack(spacing: 12) {
            Button {
                playing.toggle()
                Haptics.tick()
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .typeFont(size: 17, weight: .semibold)
                    .foregroundStyle(Theme.text)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])
            if let shown {
                Text(shown.time.placeTime)
                    .typeFont(.footnote, design: .monospaced)
                    .foregroundStyle(Theme.text)
                Text(shown.future ? "FORECAST" : "PAST")
                    .typeFont(size: 9, relativeTo: .caption, weight: .bold).kerning(0.5)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(shown.future ? Theme.accent : Theme.muted.opacity(0.3), in: Capsule())
                    .foregroundStyle(shown.future ? Color.black : Theme.text)
            }
            Spacer()
        }
    }
}

// CardFillsKey is the environment flag a grid sets on its cards.
private struct CardFillsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    // cardFills reports whether a card should fill the height of the cell it is
    // given. The desktop grid turns it on. Anywhere else a card keeps its own
    // height.
    var cardFills: Bool {
        get { self[CardFillsKey.self] }
        set { self[CardFillsKey.self] = newValue }
    }
}

extension View {
    // cardHeight gives the view a fixed height, or lets it grow past that
    // height inside a card that fills its cell.
    @ViewBuilder func cardHeight(_ height: CGFloat, fills: Bool) -> some View {
        if fills {
            frame(minHeight: height, idealHeight: height, maxHeight: .infinity)
        } else {
            frame(height: height)
        }
    }
}

// GlassSection is the borderless translucent panel the dashboard sections use,
// with an optional tinted icon giving each section an identity. In a grid that
// asks its cards to fill, the panel takes the whole cell.
struct GlassSection<Content: View>: View {
    let title: String?
    var icon: String? = nil
    var tint: Color = Theme.muted
    @ViewBuilder let content: Content
    @Environment(\.cardFills) private var fills

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(spacing: 7) {
                    if let icon {
                        Image(systemName: icon)
                            .typeFont(size: 12, relativeTo: .subheadline, weight: .semibold)
                            .foregroundStyle(tint)
                    }
                    Text(title)
                        .typeFont(.subheadline, design: .serif)
                        .foregroundStyle(Theme.muted)
                }
            }
            if fills {
                SpreadStack(spacing: 10) { content }
            } else {
                content
            }
        }
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .padding(14)
        .background {
            if Theme.isLight {
                RoundedRectangle(cornerRadius: 20).fill(Theme.surface)
            } else {
                RoundedRectangle(cornerRadius: 20).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 20).fill(Color.black.opacity(0.45))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(Theme.hair, lineWidth: 1)
        )
        // A card is always dark, an ink tile even on a light page, so the
        // system controls in it take their dark look.
        .environment(\.colorScheme, .dark)
    }
}

// SkyBand is the live sky as an ink band behind the top of a page on a light
// palette, set as a background of the band's content: it reaches past the
// content to the page's sides and above the top edge, and ends half the gap
// before the first card in a straight line. A dark palette has the sky behind
// everything, so the band draws nothing there.
struct SkyBand: View {
    // scene is the sky to draw.
    let scene: SkyScene
    // bleed is how far the page reaches past the content on each side.
    let bleed: CGFloat
    // gap is the space between the band's content and the first card.
    let gap: CGFloat

    var body: some View {
        if Theme.isLight {
            SkyView(scene: scene, glow: .clear)
                .padding(.horizontal, -bleed)
                .padding(.top, -800)
                .padding(.bottom, -gap / 2)
        }
    }
}

// shotSheet is the sheet a debug capture opens on launch, from
// -SkuaShotSheet: settings, layout, places, plan, moment, or day. It is nil in
// a normal run.
var shotSheet: String? {
    #if DEBUG
    UserDefaults.standard.string(forKey: "SkuaShotSheet")
    #else
    nil
    #endif
}

extension View {
    // pageList puts a sheet's list on the page: the system's own list
    // background on a dark palette, and the light page's color on a light
    // one. The background stays in place either way, so a palette change
    // while the sheet is open keeps its scroll position.
    func pageList() -> some View {
        scrollContentBackground(Theme.isLight ? .hidden : .automatic)
            .background(Theme.isLight ? Theme.page : Color.clear)
    }
}

// HourColumn is one hour in an hourly strip: its name, the sky, the
// temperature, and the rain chance once it reaches 20%. A strip with no wet
// hour leaves the rain line out, so dry nights carry no empty row.
struct HourColumn: View {
    let label: String
    let symbol: String
    let tempC: Double
    let precip: Int
    var selected = false
    var rainRow = true
    // marked flags an hour inside one of Bonxie's wildlife notes with a small
    // dot beside its name.
    var marked = false
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(spacing: 6) {
            Text(label)
                .typeFont(size: 11, relativeTo: .caption, weight: .semibold)
                .foregroundStyle(.white.opacity(selected ? 1 : 0.7))
                .lineLimit(1)
                .minimumScaleFactor(TextLayout(textSize) == .across ? 0.8 : 1)
                .overlay(alignment: .topTrailing) {
                    if marked {
                        Circle()
                            .fill(Theme.green)
                            .frame(width: 4, height: 4)
                            .offset(x: 6, y: -1)
                            .accessibilityLabel("Field note")
                    }
                }
            Image(systemName: symbol)
                .symbolRenderingMode(.multicolor)
                .typeFont(size: 17, relativeTo: .body)
                .frame(height: grownSize(20, relativeTo: .body, at: textSize))
            Text("\(f(tempC))°")
                .typeFont(size: 14, relativeTo: .footnote, weight: .semibold)
                .foregroundStyle(.white)
            if rainRow {
                Text(precip >= 20 ? "\(precip)%" : " ")
                    .typeFont(size: 10, relativeTo: .caption, weight: .bold)
                    .foregroundStyle(Theme.rain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(selected ? Color.white.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
    }
}

extension HourColumn {
    // minWidth is the narrowest an hour column may be before its name, such
    // as "10 PM", runs into the next one.
    static let minWidth: CGFloat = 46

    // step is how many hours apart the columns of a strip width wide must be
    // so that count hours, plus the present, each get at least minWidth.
    static func step(width: CGFloat, count: Int) -> Int {
        guard count > 0, width > 0 else { return 1 }
        for k in 1..<count {
            let columns = (count + k - 1) / k + 1
            if width / CGFloat(columns) >= minWidth { return k }
        }
        return count
    }

    // now is the present conditions as a column.
    static func now(_ fc: Forecast, selected: Bool = false) -> HourColumn {
        HourColumn(
            label: "Now", symbol: conditionSymbol(fc.current.condition, night: !fc.current.isDay),
            tempC: fc.current.tempC, precip: fc.hourly.first?.precipProb ?? 0, selected: selected,
            rainRow: fc.hasWetHour)
    }

    // hour is the forecast hour at index i as a column.
    static func hour(_ fc: Forecast, _ i: Int, selected: Bool = false, marked: Bool = false) -> HourColumn {
        let h = fc.hourly[i]
        return HourColumn(
            label: h.time.placeHour, symbol: conditionSymbol(h.condition, night: isNight(h.time, daily: fc.daily)),
            tempC: h.tempC, precip: h.precipProb, selected: selected, rainRow: fc.hasWetHour, marked: marked)
    }
}
