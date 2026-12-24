import SkuaCore
import SwiftUI

// MacForecastView is the desktop dashboard: a hero with the next 24 hours
// built in, the cards for going out now, the ten-day grid, then the cards for
// later in the week and for study.
struct MacForecastView: View {
    @ObservedObject private var store = MacController.shared.store
    @ObservedObject private var layout = MacController.shared.layout
    @ObservedObject private var places = MacController.shared.places
    @ObservedObject private var plans = MacController.shared.plans
    @ObservedObject private var calendar = MacController.shared.calendar
    @ObservedObject private var style = MacController.shared.style
    @ObservedObject private var tenDay = MacController.shared.tenDay
    @ObservedObject private var folds = MacController.shared.folds
    @State private var scrub: Int? = {
        #if DEBUG
        SnapshotMode.scrubOverride
        #else
        nil
        #endif
    }()
    @FocusState private var focused: Bool
    @State private var stormComps: [ComponentInstance] = (layoutPresets.first { $0.id == "storm" } ?? layoutPresets[0]).build()

    // padding is the space around the dashboard.
    private let padding: CGFloat = 28
    // gridWidth is the narrowest dashboard that shows the ten-day grid, where
    // an hour's cell still holds its number.
    private static let gridWidth: CGFloat = 780
    // askWidth is the widest the alerts card runs, so its words stay readable.
    private static let askWidth: CGFloat = 640

    var body: some View {
        ZStack {
            if Theme.isLight {
                Theme.page.ignoresSafeArea()
            } else {
                SkyView(scene: skyScene, glow: Theme.glow)
                    .ignoresSafeArea()
            }
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        let width = min(geo.size.width, 1680) - padding * 2
                        VStack(alignment: .leading, spacing: 18) {
                            status
                            if let fc = store.forecast {
                                MacHero(
                                    forecast: fc, scrub: $scrub, store: store,
                                    compact: width < MacHero.compactWidth)
                                .onChange(of: startFolded(fc, table: width >= Self.gridWidth), initial: true) {
                                    folds.byDefault = $1
                                }
                                HStack {
                                    Spacer(minLength: 0)
                                    AsOfLine(forecast: fc)
                                        .multilineTextAlignment(.trailing)
                                        .fixedSize()
                                }
                                .padding(.top, -8)
                            }
                            if !store.warnedHere {
                                AlertsAsk().frame(maxWidth: Self.askWidth)
                            }
                        }
                        .environment(\.colorScheme, .dark)
                        .background(alignment: .bottom) {
                            SkyBand(scene: skyScene, bleed: (geo.size.width - width) / 2, gap: 18)
                        }
                        if let fc = store.forecast {
                            if !store.alerts.isEmpty {
                                AlertsCard(alerts: store.alerts)
                            }
                            if store.warnedHere {
                                AlertsAsk().frame(maxWidth: Self.askWidth)
                            }
                            let table = width >= Self.gridWidth
                            if table {
                                dashboard(fc, zone: .today)
                                TenDayGrid(hours: tenDay.hours, forecast: fc, scrub: $scrub)
                                    .environment(\.typeScale, Self.typeScale)
                                dashboard(fc, zone: .later)
                            } else {
                                dashboard(fc, zone: nil)
                            }
                            WeatherCredit(source: fc.source)
                        } else if !store.failed {
                            PlaceGate {
                                ProgressView()
                                    .tint(Theme.accent)
                            }
                            .frame(maxWidth: 460)
                            .frame(maxWidth: .infinity, minHeight: max(0, geo.size.height - padding * 2 - 18))
                        }
                    }
                    .padding(padding)
                    .frame(maxWidth: 1680)
                    .frame(maxWidth: .infinity)
                }
            }
            .id(style.token)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.rightArrow) { step(1) }
        .onKeyPress(.leftArrow) { step(-1) }
        .onKeyPress(.escape) {
            guard scrub != nil else { return .ignored }
            scrub = nil
            return .handled
        }
    }

    // step moves the hero's hour by offset through the coming hours, from now
    // onward, and back to now before the first of them.
    private func step(_ offset: Int) -> KeyPress.Result {
        guard let fc = store.forecast else { return .ignored }
        let hours = fc.upcomingHours()
        guard !hours.isEmpty else { return .ignored }
        let at = scrub.flatMap { hours.firstIndex(of: $0) } ?? -1
        let next = min(hours.count - 1, max(-1, at + offset))
        scrub = next < 0 ? nil : hours[next]
        Haptics.tick()
        return .handled
    }

    // dashboard flows one zone's cards that have data into columns, the radar
    // leading the today zone. A nil zone holds every card, for a window too
    // narrow for the ten-day grid between the zones.
    private func dashboard(_ fc: Forecast, zone: DashZone?) -> some View {
        DashboardGrid {
            if zone != .later, folds.radarShown, let radar = store.radar, !radar.frames.isEmpty {
                MacCard(
                    key: CardFolds.radarKey, name: "Radar", icon: "dot.radiowaves.left.and.right",
                    tint: Theme.cyan, onRemove: { folds.radarShown = false }
                ) {
                    RadarTile(radar: radar, store: store)
                }
                .cardSize(folds.isFolded(CardFolds.radarKey) ? .bar : .radar)
            }
            ForEach(cards(fc, in: zone)) { comp in
                let meta = kindMeta(comp.kind)
                let key = comp.id.uuidString
                MacCard(
                    key: key, name: meta.name, icon: meta.icon, tint: meta.tint,
                    onRemove: removal(comp)
                ) {
                    card(comp, fc)
                }
                .cardSize(folds.isFolded(key) ? .bar : size(comp.kind))
            }
        }
        .environment(\.cardFills, true)
        .environment(\.typeScale, Self.typeScale)
    }

    // size is how a card of kind may be placed, carrying its group so the
    // grid keeps the group's saved order down the page.
    private func size(_ kind: String) -> CardSize {
        .of(kind, group: DashZone.place(kind, storm: smartStormActive).group)
    }

    // typeScale sizes card text from the phone's sizes for desk distance. A
    // debug launch may pass -SkuaTypeScale to try another.
    private static var typeScale: CGFloat {
        #if DEBUG
        let tried = UserDefaults.standard.double(forKey: "SkuaTypeScale")
        if tried > 0 { return tried }
        #endif
        return 1.1
    }

    // removal hides a card in the saved layout, keeping its settings for when
    // it is added back. Cards from the storm layout or a debug preset are not
    // in the saved layout, so they only fold.
    private func removal(_ comp: ComponentInstance) -> (() -> Void)? {
        guard layout.components.contains(where: { $0.id == comp.id }) else { return nil }
        return {
            if let i = layout.components.firstIndex(where: { $0.id == comp.id }) {
                layout.components[i].on = false
            }
        }
    }

    // card draws one card, clipped so nothing spills past its corners.
    private func card(_ comp: ComponentInstance, _ fc: Forecast) -> some View {
        CardView(
            comp: comp, forecast: fc, store: store, layout: layout, places: places, plans: plans,
            calendar: calendar
        )
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    // comps is the saved layout, or the storm layout while it is raining and
    // smart storm is on. A debug capture may name a preset to show in its place.
    private var comps: [ComponentInstance] {
        #if DEBUG
        if let preset = SnapshotMode.presetComponents { return preset }
        #endif
        return (smartStormActive ? stormComps : layout.components).filter(\.on)
    }

    // cards lists a zone's cards that have data: grouped by what each answers,
    // and in saved order inside a group, so dragging in Customize Dashboard
    // still means something. During a storm every card but the week's sits in
    // the today zone.
    private func cards(_ fc: Forecast, in zone: DashZone?) -> [ComponentInstance] {
        let storm = smartStormActive
        let shown = comps.filter { CardView.hasContent($0.kind, forecast: fc, store: store) }
        let placed = shown.enumerated().map { (order, comp) in
            (comp: comp, order: order, place: DashZone.place(comp.kind, storm: storm))
        }
        return placed
            .filter { zone == nil || $0.place.zone == zone }
            .sorted { ($0.place.group, $0.order) < ($1.place.group, $1.order) }
            .map(\.comp)
    }

    // startFolded lists the cards that start folded because another part of
    // the page already says the same: the week while the ten-day grid shows,
    // and the details grid beside Conditions.
    private func startFolded(_ fc: Forecast, table: Bool) -> Set<String> {
        let shown = comps.filter { CardView.hasContent($0.kind, forecast: fc, store: store) }
        let gauges = shown.contains { $0.kind == "gauges" }
        return Set(
            shown.filter { ($0.kind == "daily" && table) || ($0.kind == "details" && gauges) }
                .map(\.id.uuidString))
    }

    // smartStormActive reports whether the storm layout should take over.
    private var smartStormActive: Bool {
        guard UserDefaults.standard.bool(forKey: "skua.smartstorm"),
            let c = store.forecast?.current.condition.lowercased()
        else { return false }
        return c.contains("rain") || c.contains("storm") || c.contains("drizzle")
            || c.contains("thunder")
    }

    // skyScene follows whatever hour is displayed, so hovering over tonight's
    // rain darkens the whole window.
    private var skyScene: SkyScene {
        guard let d = store.forecast?.readout(scrub: scrub) else { return .clear() }
        return SkyScene.from(condition: d.condition, isDay: !d.night)
    }

    // status reports a failed fetch, with or without older data on screen.
    @ViewBuilder
    private var status: some View {
        if store.failed, store.forecast == nil {
            GlassSection(title: nil) {
                NoConnection(text: "No connection. Skua will try again on its own.") {
                    await MacController.shared.load()
                }
            }
        } else if store.failed {
            Label("Offline, showing the last fetch", systemImage: "wifi.slash")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial, in: Capsule())
        }
    }
}

// MacHero is the top of the dashboard: the sky with the reading on the left,
// Bonxie's log on the right, and the next 24 hours along the bottom. The sun
// or moon travels the open sky between the reading and the log. Hovering an
// hour shows that hour everywhere.
struct MacHero: View {
    let forecast: Forecast
    @Binding var scrub: Int?
    @ObservedObject var store: WeatherStore
    // compact puts Bonxie's log in a band under the sky for narrow windows.
    var compact = false
    // spots is where the reading and the log sit, measured each layout.
    @State private var spots = Spots()

    // compactWidth is the dashboard width below which the log moves under the sky.
    static let compactWidth: CGFloat = 900
    // space names the hero's coordinate space.
    private static let space = "hero"
    // stripHeight matches HourlyStrip's height.
    private static let stripHeight: CGFloat = 92

    // Spots holds measured frames in the hero's coordinates.
    private struct Spots: Equatable {
        var size: CGSize = .zero
        var reading: CGRect = .zero
        var log: CGRect = .zero
    }

    var body: some View {
        let d = forecast.readout(scrub: scrub)
        let arc = arc
        VStack(spacing: 0) {
            if compact {
                VStack(spacing: 0) {
                    readingArea(d)
                    logBand
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    readingArea(d)
                    logColumn
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HourlyStrip(forecast: forecast, scrub: $scrub, marked: store.wildlifeHours(forecast))
        }
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { spots.size = $0 }
        .background {
            HeroScene(
                scene: SkyScene.from(condition: d.condition, isDay: !night(d)),
                dayFraction: dayFraction,
                arcX: arc.x, arcY: arc.y, arcRise: arc.rise, cover: d.cover)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(Theme.hair, lineWidth: 1))
        .animation(.snappy(duration: 0.2), value: scrub)
    }

    // readingArea is the reading in the top-left of the sky with the quick
    // facts at its foot, measured so the sun can keep clear of both.
    private func readingArea(_ d: Readout) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            reading(d)
            Spacer(minLength: 18)
            HeroFacts(forecast: forecast, onSky: true)
                .fixedSize()
        }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(Self.space))
            } action: { spots.reading = $0 }
            .padding(.horizontal, compact ? 24 : 32)
            .padding(.top, 26)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity, minHeight: 280, maxHeight: .infinity, alignment: .topLeading)
    }

    // arc is the open sky the sun or moon travels, as fractions of the hero:
    // from just right of the reading to just left of the log, rising from
    // above the hourly strip, or the band when compact, to near the top.
    private var arc: (x: ClosedRange<Double>, y: Double, rise: Double) {
        let s = spots.size
        guard s.width > 0, s.height > 0, spots.reading.width > 0 else { return (0.5...0.6, 0.5, 0.2) }
        // reach is the sun's radius plus its rays and glow, so nothing of it
        // touches the reading or the log.
        let reach: CGFloat = 80
        var right = s.width - reach
        var bottom = s.height - Self.stripHeight - 48
        if hasLog, spots.log.width > 0 {
            if compact {
                bottom = spots.log.minY - 48
            } else {
                right = spots.log.minX - reach
            }
        }
        let left = min(spots.reading.maxX + reach, right)
        let top: CGFloat = 72
        return (
            Double(left / s.width)...Double(right / s.width),
            Double(bottom / s.height),
            Double(max(0, bottom - top) / s.height))
    }

    // reading is the hour's label, temperature, conditions, and a line of
    // supporting numbers.
    private func reading(_ d: Readout) -> some View {
        let today = forecast.daily.first
        return VStack(alignment: .leading, spacing: 4) {
            Text(d.label.uppercased())
                .font(.system(size: 12, weight: .bold))
                .kerning(1.6)
                .foregroundStyle(.white.opacity(0.75))
            HStack(alignment: .center, spacing: 14) {
                Text("\(f(d.temp))°")
                    .font(.system(size: 108, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                Image(systemName: conditionSymbol(d.condition, night: d.night))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 46))
            }
            Text(d.condition)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { supporting(d, today) }
                VStack(alignment: .leading, spacing: 2) { supporting(d, today) }
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.top, 2)
        }
        .fixedSize()
        .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
    }

    // supporting is the high and low with feels-like and wind, or the
    // chance of rain or snow while an hour is selected.
    @ViewBuilder
    private func supporting(_ d: Readout, _ today: DailyPoint?) -> some View {
        if let today {
            Text("H \(f(today.highC))°  L \(f(today.lowC))°")
        }
        if scrub == nil {
            Text("Feels \(f(forecast.current.apparentTempC))°")
            unitText("Wind \(mph(forecast.current.windKph)) \(unitSpeed())")
        } else {
            Text("\(d.falls.capitalized) \(d.precip)%")
        }
    }

    // hasLog reports whether Bonxie has a line to show.
    private var hasLog: Bool { store.voice?.line != nil }

    // art is the name of Bonxie's picture, nil during a warning.
    // While an hour is selected she dresses for that hour's weather.
    private var art: String? {
        #if DEBUG
        if let tried = SnapshotMode.artOverride { return tried }
        #endif
        guard !store.warningActive else { return nil }
        if let i = scrub, forecast.hourly.indices.contains(i) {
            let h = forecast.hourly[i]
            return WeatherStore.artAsset(SkuacoreHourArt(
                h.condition, h.apparentTempC ?? h.tempC, h.precipMM, h.windKph, h.windGustKph ?? 0,
                !isNight(h.time, daily: forecast.daily)))
        }
        return store.bonxieArt
    }

    // dayFraction is the sun's progress through the day at the shown hour. A
    // debug capture may set it to try the sun at another hour.
    private var dayFraction: Double {
        #if DEBUG
        if let tried = SnapshotMode.dayOverride { return tried }
        #endif
        if let i = scrub, forecast.hourly.indices.contains(i) {
            return forecast.dayFraction(at: forecast.hourly[i].time)
        }
        return forecast.dayFraction
    }

    // night reports whether the shown hour is dark, following a debug
    // capture's day setting when there is one.
    private func night(_ d: Readout) -> Bool {
        #if DEBUG
        if let tried = SnapshotMode.dayOverride { return tried < 0 || tried > 1 }
        #endif
        return d.night
    }

    // ground is the log's backdrop: the dark her pictures are painted on, so
    // she stands in the log rather than in a box.
    private var ground: Color {
        art == "BonxieNight"
            ? Color(red: 3 / 255, green: 12 / 255, blue: 41 / 255)
            : Color(red: 13 / 255, green: 17 / 255, blue: 22 / 255)
    }

    // logColumn is Bonxie's log down the right of a wide hero: her line at
    // the top, and her picture standing at the foot of the column.
    @ViewBuilder
    private var logColumn: some View {
        if let line = store.voice?.line {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    logHeader
                    logText(line)
                }
                Spacer(minLength: 6)
                if let art {
                    portrait(art, side: 200)
                        .frame(maxWidth: .infinity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: art)
            .padding(.horizontal, 26)
            .padding(.top, 24)
            .padding(.bottom, art == nil ? 24 : 0)
            .frame(width: logWidth)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(ground)
            .overlay(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.10)).frame(width: 1)
            }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(Self.space))
            } action: { spots.log = $0 }
        }
    }

    // logBand is Bonxie's log across a compact hero, under the sky.
    @ViewBuilder
    private var logBand: some View {
        if let line = store.voice?.line {
            HStack(alignment: .center, spacing: 18) {
                if let art {
                    portrait(art, side: 140)
                }
                VStack(alignment: .leading, spacing: 10) {
                    logHeader
                    logText(line)
                }
                .padding(.vertical, 20)
            }
            .animation(.easeInOut(duration: 0.25), value: art)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ground)
            .overlay(alignment: .top) {
                Rectangle().fill(.white.opacity(0.10)).frame(height: 1)
            }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(Self.space))
            } action: { spots.log = $0 }
        }
    }

    // logWidth is the wide log's width, about a third of the hero.
    private var logWidth: CGFloat {
        min(420, max(340, spots.size.width * 0.34))
    }

    // logHeader names whose words these are.
    private var logHeader: some View {
        Text("BONXIE'S LOG")
            .font(.system(size: 11, weight: .bold))
            .kerning(1.8)
            .foregroundStyle(.white.opacity(0.55))
    }

    // logText is her line, then the day's correction when the forecast moved.
    // While an hour is selected it is her read of that hour instead, so the
    // log never sets the present beside another hour's sky, with the field
    // note whose window holds that hour under it. A warning stays, since it
    // is not about one hour.
    private func logText(_ line: String) -> some View {
        let plain = !store.warningActive
        let hour = scrub.flatMap { plain && forecast.hourly.indices.contains($0) ? forecast.hourly[$0] : nil }
        let note = hour.flatMap { store.note(at: $0.time) }
        return VStack(alignment: .leading, spacing: 10) {
            unitText(hour.map(hourLine) ?? line)
                .font(.system(size: 21, weight: .regular, design: .serif))
                .lineSpacing(3)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if let note {
                VStack(alignment: .leading, spacing: 4) {
                    Text(note.title.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .kerning(1.4)
                        .foregroundStyle(Theme.green.opacity(0.9))
                    Text(note.text)
                        .font(.system(size: 15, design: .serif))
                        .lineSpacing(2)
                        .foregroundStyle(.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if hour == nil, plain, let correction = store.correction {
                Text(correction)
                    .font(.system(size: 15, design: .serif).italic())
                    .foregroundStyle(.white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // hourLine is her plain read of one hour: the sky and temperature, then
    // only what matters about it, from that hour's own numbers.
    private func hourLine(_ h: HourlyPoint) -> String {
        var parts = ["\(h.time.placeHour): \(f(h.tempC))° and \(h.condition.lowercased())."]
        if let feels = h.apparentTempC, abs(feels - h.tempC) >= 3 {
            parts.append("Feels like \(f(feels))°.")
        }
        if h.precipProb >= showerChance {
            parts.append("\(h.precipProb)% chance of \(h.falls).")
        }
        if let gust = h.windGustKph, gust >= 40 {
            parts.append("Gusts to \(mph(gust)) \(unitSpeed()).")
        }
        if let uv = h.uvIndex, uv >= 6, !isNight(h.time, daily: forecast.daily) {
            parts.append("UV \(Int(uv.rounded())), so cover up.")
        }
        return parts.joined(separator: " ")
    }

    // portrait is her picture, cut tight around her and scaled ahead of time
    // for the screen, with its edges fading into the log's ground.
    private func portrait(_ art: String, side: CGFloat) -> some View {
        Image(art + "Tile")
            .resizable()
            .interpolation(.high)
            .frame(width: side, height: side)
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                        .init(color: .black, location: 0.9), .init(color: .clear, location: 1),
                    ],
                    startPoint: .leading, endPoint: .trailing)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                .init(color: .black, location: 0.94), .init(color: .clear, location: 1),
                            ],
                            startPoint: .top, endPoint: .bottom)
                    }
            }
            .accessibilityHidden(true)
    }
}

// HourlyStrip is the row along the bottom of the hero: the present
// conditions, then the hours still to come. Hovering an hour selects it, and
// leaving the strip returns to now. Narrow windows space the hours out so
// each name has room.
struct HourlyStrip: View {
    let forecast: Forecast
    @Binding var scrub: Int?
    // marked holds the start of each hour inside a wildlife note's window,
    // which its column flags with a small dot.
    var marked: Set<Date> = []

    var body: some View {
        GeometryReader { geo in
            let hours = forecast.upcomingHours()
            let step = HourColumn.step(width: geo.size.width - 24, count: hours.count)
            let shown = stride(from: 0, to: hours.count, by: step).map { hours[$0] }
            HStack(spacing: 0) {
                HourColumn.now(forecast)
                    .onHover { inside in
                        if inside, scrub != nil {
                            scrub = nil
                            Haptics.tick()
                        }
                    }
                ForEach(shown, id: \.self) { i in
                    HourColumn.hour(forecast, i, selected: scrub == i, marked: marked.contains(forecast.hourly[i].time))
                        .onHover { inside in
                            if inside, scrub != i {
                                scrub = i
                                Haptics.tick()
                            }
                        }
                }
            }
            .padding(.horizontal, 12)
            .frame(maxHeight: .infinity)
        }
        .frame(height: 92)
        .background(Color.black.opacity(0.32))
        .onHover { inside in
            if !inside { scrub = nil }
        }
    }
}

// DashZone is a band of the Mac dashboard. Today holds what a glance before
// going out needs, above the ten-day grid: the weather first, and the wildlife
// card last, down the far column. Later holds the week, study, and sky cards,
// under it. The phone keeps its own scroll order.
enum DashZone {
    case today
    case later

    // groups lists each zone's groups of kinds, in page order. Wildlife is
    // listed last so it follows every weather card, during a storm too.
    private static let groups: [(zone: DashZone, kinds: [String])] = [
        (.today, ["nowcast", "lightning"]),
        (.today, ["flight", "plans", "changes"]),
        (.today, ["gauges", "wind", "comfort", "uv", "air"]),
        (.today, ["tides", "marine"]),
        (.later, ["daily", "graph", "details"]),
        (.later, ["sun", "moon", "aurora", "fact"]),
        (.today, ["wildlife"]),
    ]

    // place finds a kind's zone and group. A kind not listed goes in the
    // later zone after the listed ones. During a storm every kind but the
    // week sits in today.
    static func place(_ kind: String, storm: Bool) -> (zone: DashZone, group: Int) {
        let group = groups.firstIndex { $0.kinds.contains(kind) } ?? groups.count
        let zone = group < groups.count ? groups[group].zone : .later
        if storm, kind != "daily" { return (.today, group) }
        return (zone, group)
    }
}
