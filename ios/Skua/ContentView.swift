import CoreLocation
import SwiftUI

// ContentView is the app: an animated sky with swipeable pages on top.
struct ContentView: View {
    @StateObject private var store = WeatherStore()
    @StateObject private var location = LocationProvider()
    @StateObject private var layout = LayoutStore()
    @StateObject private var places = PlacesStore()
    @StateObject private var plans = PlansStore()
    @StateObject private var calendar = CalendarStore()
    @StateObject private var alertsAccess = AlertsAccess()
    @StateObject private var style = StyleStore()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(VoiceChoice.key) private var level = VoiceChoice.standard
    @State private var page = 0
    // textSize is the reader's text size.
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var scrub: Int?
    @State private var showLayout = false
    @State private var showPlaces = false
    // hereWanted remembers a tap on My location in the place search, acted on
    // once the search has closed, since it may raise an alert of its own.
    @State private var hereWanted = false
    @State private var showSettings = false
    #if DEBUG
    // showPlanShot opens the new plan sheet for a -SkuaShotSheet plan capture,
    // whatever cards the layout shows.
    @State private var showPlanShot = false
    #endif
    // showBuilder opens the complication builder at launch for a debug
    // capture given -SkuaShotBuilder.
    @State private var showBuilder = ContentView.builderShot != nil
    @State private var heroWidth: CGFloat = 320
    // barHeight is how much of the page's foot the floating tab bar covers.
    @State private var barHeight: CGFloat = 64
    @State private var scrubHorizontal: Bool?
    @State private var stormComps: [ComponentInstance] = (layoutPresets.first { $0.id == "storm" } ?? layoutPresets[0]).build()

    var body: some View {
        ZStack {
            if let light = Theme.active.light {
                light.background.ignoresSafeArea()
            } else {
                SkyView(scene: skyScene, glow: Theme.glow)
            }
            TabView(selection: $page) {
                today.tag(0)
                RadarPane(store: store, bottomInset: barHeight - 6).tag(1)
                SkuaTab(store: store, level: $level).tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .id(style.token)
            if Theme.isLight {
                statusSky
            }
            VStack {
                Spacer()
                TabBar(page: $page) { showPlaces = true }
                    .background(
                        GeometryReader { g in
                            Color.clear
                                .onAppear { barHeight = g.size.height }
                                .onChange(of: g.size.height) { barHeight = $0 }
                        }
                    )
            }
        }
        .task {
            store.outings = { [calendar, plans] in (calendar.events, plans.plans) }
            if !Self.recordedShoot {
                CloudSync.start()
            }
            SharedStore.shareUnits()
            WatchLink.shared.start()
            AlertPresenter.install()
            await alertsAccess.refresh()
            if !Self.quietLaunch {
                location.start(hasPlace: store.coordinate != nil)
            } else if Self.askAlerts {
                await alertsAccess.ask()
                #if DEBUG
                RainAlert.forgetForCapture()
                #endif
            }
            calendar.refresh()
            await store.load(level: level, next: calendar.nextEvent)
            #if DEBUG
            await WidgetGallery.run(store)
            if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-SkuaShotLink"),
               i + 1 < ProcessInfo.processInfo.arguments.count,
               let url = URL(string: ProcessInfo.processInfo.arguments[i + 1]) {
                open(url)
            }
            switch shotSheet {
            case "settings": showSettings = true
            case "layout": showLayout = true
            case "places": showPlaces = true
            case "plan": showPlanShot = true
            default: break
            }
            #endif
        }
        .modifier(AskHost(
            store: store, location: location, alerts: alertsAccess, calendar: calendar,
            choosePlace: { showPlaces = true }))
        .sheet(isPresented: $showLayout) {
            LayoutSheet(layout: layout)
                .holdsAlerts()
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(style: style, forecastSource: store.forecast?.source, forecast: store.forecast,
                          placeName: store.placeName, location: location, alerts: alertsAccess, calendar: calendar) {
                Task { await store.load(level: level, next: calendar.nextEvent) }
            }
            .holdsAlerts()
        }
        #if DEBUG
        .sheet(isPresented: $showPlanShot) {
            PlanAddSheet(plans: plans, places: places)
        }
        .fullScreenCover(isPresented: $showBuilder) {
            NavigationStack {
                DesignBuilderView(forecast: store.forecast, place: store.placeName, open: Self.builderShot)
            }
            .preferredColorScheme(.dark)
        }
        #endif
        .sheet(isPresented: $showPlaces) {
            if hereWanted {
                hereWanted = false
                location.request(hasPlace: store.coordinate != nil)
            }
        } content: {
            LocationSheet(places: places) { coord, name in
                show(coord, name: name)
            } onMyLocation: {
                hereWanted = true
            }
            .holdsAlerts()
        }
        .onChange(of: level) { newLevel in
            Haptics.tick()
            Task { await store.reloadVoice(level: newLevel, next: calendar.nextEvent) }
        }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            Task { await RainActivityController.sweep() }
            style.refresh()
            calendar.refresh()
            Task { await alertsAccess.refresh() }
            Task { await store.reloadIfStale(level: level, next: calendar.nextEvent) }
        }
        .onChange(of: alertsAccess.permission) { answer in
            if let answer { WatchLink.shared.permissionRead(answer) }
        }
        .onReceive(NotificationCenter.default.publisher(for: WatchLink.settingsChanged)) { _ in
            style.refresh()
            Task { await store.load(level: level, next: calendar.nextEvent) }
        }
        .onReceive(NotificationCenter.default.publisher(for: CloudSync.didChange)) { _ in
            places.reload()
            plans.reload()
            layout.reload()
            style.refresh()
            Task { await store.reloadVoice(level: level, next: calendar.nextEvent) }
        }
        .onChange(of: calendar.events) { _ in
            Task { await store.reloadVoice(level: level, next: calendar.nextEvent) }
        }
        .onChange(of: plans.plans) {
            Task { await store.reloadEventNotes() }
        }
        .onOpenURL { url in open(url) }
        .onReceive(location.$fix) { fix in
            guard let fix else { return }
            store.useFix(fix)
            Task { await store.nameFix(fix) }
            Task { await store.load(level: level, next: calendar.nextEvent) }
        }
    }

    // show switches to a chosen place and loads it.
    private func show(_ coord: CLLocationCoordinate2D, name: String) {
        location.placeChosen()
        store.use(coord, name: name)
        Task { await store.load(level: level, next: calendar.nextEvent) }
    }

    // open follows a link from a widget, a control, or a Live Activity: the
    // phone's own location, a place, or the radar.
    private func open(_ url: URL) {
        guard let link = AppLink.parse(url) else { return }
        switch link {
        case .radar:
            page = 1
        case .forecast:
            page = 0
        case .here:
            page = 0
            if !store.isDeviceFix { location.requestQuietly() }
        case .place(let p):
            page = 0
            if !store.isDeviceFix, let at = store.coordinate, abs(at.latitude - p.lat) <= 0.0001,
               abs(at.longitude - p.lon) <= 0.0001 { return }
            show(CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), name: p.name)
        }
    }

    // smartStormActive reports whether the storm layout should take over.
    private var smartStormActive: Bool {
        guard UserDefaults.standard.bool(forKey: "skua.smartstorm"),
            let c = store.forecast?.current.condition.lowercased()
        else { return false }
        return c.contains("rain") || c.contains("storm") || c.contains("drizzle")
            || c.contains("thunder")
    }

    // skyScene follows whatever hour is displayed, so scrubbing into tonight's
    // rain darkens the whole sky.
    private var skyScene: SkyScene {
        guard let d = store.forecast?.readout(scrub: scrub) else { return .clear() }
        return SkyScene.from(condition: d.condition, isDay: !d.night)
    }

    // dayFraction is the sun's progress through today, from the forecast.
    private var dayFraction: Double { store.forecast?.dayFraction ?? 0.5 }

    // moonPhase drives the hero moon's shape.
    private var moonPhase: Double { store.forecast?.moon?.phase ?? 0.5 }

    // today is the main page: hero, voice, and the glass sections.
    private var today: some View {
        ScrollView {
            VStack(spacing: 14) {
              VStack(spacing: 14) {
                header
                if !places.places.isEmpty {
                    locationsBar
                }
                if store.failed, store.forecast == nil {
                    GlassSection(title: nil) {
                        NoConnection(text: "No connection. Skua will try again when you come back to the app.") {
                            await store.load(level: level, next: calendar.nextEvent)
                        }
                    }
                } else if store.failed {
                    HStack(spacing: 6) {
                        Image(systemName: "wifi.slash")
                            .typeFont(size: 10, relativeTo: .caption, weight: .semibold)
                        Text("Offline, showing the last fetch")
                            .typeFont(size: 11, relativeTo: .caption, weight: .semibold)
                    }
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: TextLayout(textSize).chip())
                }
                PlaceGate { hero }
                if let fc = store.forecast {
                    PhoneHourStrip(forecast: fc, scrub: $scrub)
                }
                if !store.warnedHere {
                    AlertsAsk()
                }
                if let fc = store.forecast, scrub == nil {
                    HeroFacts(forecast: fc)
                }
                if let fc = store.forecast {
                    AsOfLine(forecast: fc)
                }
              }
              .background(alignment: .bottom) { SkyBand(scene: skyScene, bleed: 16, gap: 14) }
                AlertsSection(alerts: store.alerts, unchecked: store.warningsUnchecked)
                if store.warnedHere {
                    AlertsAsk()
                }
                if let fc = store.forecast {
                    if smartStormActive {
                        HStack(spacing: 6) {
                            Image(systemName: "cloud.bolt.rain.fill")
                                .typeFont(size: 11, relativeTo: .caption, weight: .semibold)
                            Text("Storm layout active")
                                .typeFont(size: 12, relativeTo: .footnote, weight: .semibold)
                        }
                        .foregroundStyle(Theme.isLight ? Theme.pageText : Theme.purple)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Theme.violet.opacity(0.18), in: TextLayout(textSize).chip())
                    }
                    ForEach((smartStormActive ? stormComps : layout.components).filter(\.on)) { comp in
                        CardView(
                            comp: comp, forecast: fc, store: store, layout: layout, places: places,
                            plans: plans, calendar: calendar)
                    }
                    WeatherCredit(source: fc.source)
                        .environment(\.colorScheme, Theme.pageScheme)
                    Button {
                        showLayout = true
                        Haptics.tick()
                    } label: {
                        Label("Customize layout", systemImage: "slider.horizontal.3")
                            .typeFont(size: 14, relativeTo: .footnote, weight: .semibold)
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Theme.accent, in: TextLayout(textSize).chip(radius: 22))
                    }
                    .padding(.top, 6)
                } else if !store.failed {
                    PlaceWait()
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, barHeight + 28)
        }
        .refreshable { await store.load(level: level, next: calendar.nextEvent) }
    }

    // statusSky keeps the sky behind the status bar on a light page, so the
    // band reaches the top edge and the clock stays white over it.
    private var statusSky: some View {
        GeometryReader { g in
            SkyView(scene: skyScene, glow: .clear)
                .frame(height: g.safeAreaInsets.top)
                .ignoresSafeArea(edges: .top)
        }
        .allowsHitTesting(false)
    }

    // builderShot is the design or template a debug capture opens the
    // complication builder on, from -SkuaShotBuilder, "list" for its list,
    // and nil for the normal app.
    static var builderShot: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "SkuaShotBuilder")
        #else
        nil
        #endif
    }

    // recordedShoot reports a debug capture that replays a recorded day. It
    // keeps iCloud out, so a layout or palette synced in from another run
    // cannot change the shots, and the shoot's own choices never sync out.
    private static var recordedShoot: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-SkuaShotFixture")
        #else
        false
        #endif
    }

    // quietLaunch skips the permission prompts in a debug run launched with
    // -SkuaQuiet, so a simulator capture shows the app and not a dialog.
    private static var quietLaunch: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-SkuaQuiet")
        #else
        false
        #endif
    }

    // askAlerts asks only for notification permission in a quiet debug run
    // launched with -SkuaAskAlerts, so a capture can show a rain alert.
    private static var askAlerts: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-SkuaAskAlerts")
        #else
        false
        #endif
    }

    // locationsBar is the constant row of places, one tap to jump.
    private var locationsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                placeChip(
                    "My location", icon: "location.fill", seeking: location.isSeeking, active: store.isDeviceFix
                ) {
                    location.request(hasPlace: store.coordinate != nil)
                }
                ForEach(places.places) { p in
                    placeChip(p.name, active: store.isShowing(p)) {
                        show(CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), name: p.name)
                    }
                    .contextMenu {
                        Button(role: .destructive) {
                            places.remove(p)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                }
                Button {
                    showPlaces = true
                    Haptics.tick()
                } label: {
                    Image(systemName: "plus")
                        .typeFont(size: 11, relativeTo: .caption, weight: .semibold)
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
        }
    }

    // placeChip is one location in the bar. While Skua is seeking the phone, a
    // spinner stands in for the icon.
    private func placeChip(
        _ name: String, icon: String? = nil, seeking: Bool = false, active: Bool, action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            Haptics.tick()
        } label: {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .opacity(seeking ? 0 : 1)
                        .overlay {
                            if seeking {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(active ? Color.black : Theme.muted)
                            }
                        }
                        .accessibilityHidden(seeking)
                }
                Text(name)
                    .accessibilityLabel(seeking ? "\(name), looking" : name)
            }
                .typeFont(size: 12, relativeTo: .footnote, weight: .semibold)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    active ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial),
                    in: Capsule())
                .foregroundStyle(active ? Color.black : Theme.muted)
        }
    }

    // header names the place under a small wordmark, with the layout editor a
    // tap away.
    private var header: some View {
        // well is the menu's circle, which keeps its margin around the symbol.
        let well = 24 + grownSize(16, relativeTo: .callout, at: min(textSize, .xxxLarge))
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text("SKUA")
                    .typeFont(size: 11, relativeTo: .caption, weight: .semibold)
                    .kerning(2)
                    .foregroundStyle(Theme.muted)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                PlaceTitle(name: store.placeName, here: store.isDeviceFix, room: heroWidth - well - 8)
            }
            Spacer()
            Menu {
                Button {
                    showLayout = true
                } label: {
                    Label("Customize dashboard", systemImage: "square.grid.2x2")
                }
                Menu {
                    ForEach(VoiceChoice.all, id: \.self) { l in
                        Button {
                            level = l
                        } label: {
                            if l == level {
                                Label(l.capitalized, systemImage: "checkmark")
                            } else {
                                Text(l.capitalized)
                            }
                        }
                    }
                } label: {
                    Label("Personality", systemImage: "theatermasks.fill")
                }
                Divider()
                Button {
                    showSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape.fill")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .typeFont(size: 16, relativeTo: .callout, weight: .semibold)
                    .foregroundStyle(Theme.text)
                    .frame(width: well, height: well)
                    .background(.ultraThinMaterial, in: Circle())
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
        .padding(.top, 4)
    }

    // hero is the vivid weather scene with the temperature readout and the time
    // scrubber: drag across it to travel through the day, and the sky follows.
    private var hero: some View {
        // The scene's inner margin is 16 points a side.
        let fit = store.forecast.map(HeroFit.init)
        let under = fit?.under(width: heroWidth - 32, at: textSize) ?? false
        return ZStack(alignment: .top) {
            Color.clear
            if let fc = store.forecast {
                HeroReadout(
                    readout: fc.readout(scrub: scrub), forecast: fc, store: store,
                    scrubbing: scrub != nil, longest: under ? fit?.longest : nil
                )
                .padding(16)
            }
        }
        // The card grows to hold its words where they stand in one column.
        .frame(minHeight: 280, maxHeight: textSize.isAccessibilitySize || under ? nil : 280)
        .background {
            HeroScene(
                scene: skyScene, dayFraction: dayFraction,
                cover: store.forecast?.readout(scrub: scrub).cover ?? .clear)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .contentShape(Rectangle())
        .background(
            GeometryReader { g in
                Color.clear
                    .onAppear { heroWidth = g.size.width }
                    .onChange(of: g.size.width) { heroWidth = $0 }
            }
        )
        .gesture(
            DragGesture(minimumDistance: 14)
                .onChanged { g in
                    // Decide direction on the first move so a vertical pull
                    // falls through to the scroll view's refresh.
                    if scrubHorizontal == nil {
                        scrubHorizontal = abs(g.translation.width) > abs(g.translation.height) * 1.3
                    }
                    guard scrubHorizontal == true, let fc = store.forecast else { return }
                    // The left edge is now, then each hour still to come.
                    let hours = fc.upcomingHours()
                    let slot = min(hours.count, max(0, Int(g.location.x / max(1, heroWidth) * CGFloat(hours.count + 1))))
                    let idx = slot == 0 ? nil : hours[slot - 1]
                    if idx != scrub {
                        scrub = idx
                        Haptics.tick()
                    }
                }
                .onEnded { _ in
                    scrubHorizontal = nil
                    if scrub != nil {
                        withAnimation(.snappy(duration: 0.25)) { scrub = nil }
                    }
                }
        )
    }
}

// PlaceTitle is the place's name at the top of the page, after an arrow when it
// is where the reader stands. It grows with the text size up to 1.3 times.
struct PlaceTitle: View {
    // name is the place's name, empty until one is known.
    let name: String
    // here reports whether the place is the reader's own position.
    let here: Bool
    // room is the width the arrow and the name share.
    let room: CGFloat
    @Environment(\.dynamicTypeSize) private var textSize

    // base is the name's size at the default text size.
    static let base: CGFloat = 30
    // arrow is the width the arrow and its gap take at the default text size.
    private static let arrow: CGFloat = 28

    // size is the name's size: it grows until its longest word would no longer
    // fit on a line, and never drops below the default.
    static func size(_ name: String, room: CGFloat, at textSize: DynamicTypeSize) -> CGFloat {
        let grown = min(grownSize(base, relativeTo: .largeTitle, at: textSize), base * 1.3)
        guard grown > base else { return base }
        let plain = UIFont.systemFont(ofSize: base, weight: .semibold)
        let font = plain.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: base) } ?? plain
        let widest = name.split(separator: " ").map {
            ceil((String($0) as NSString).size(withAttributes: [.font: font]).width)
        }.max() ?? 0
        guard widest > 0 else { return grown }
        return max(base, min(grown, base * (room / widest) * 0.98))
    }

    var body: some View {
        let growth = Self.size(name, room: here ? room - Self.arrow * 1.3 : room, at: textSize) / Self.base
        HStack(spacing: 8) {
            if here {
                Image(systemName: "location.fill")
                    .font(.system(size: 16 * growth, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }
            if !name.isEmpty {
                Text(name)
                    .font(.system(size: Self.base * growth, weight: .semibold, design: .serif))
                    .foregroundStyle(Theme.text)
                    .lineLimit(TextLayout(textSize) == .across ? 2 : 3)
            }
        }
    }
}

// TabBar is the floating pill navigation with the search well beside it. It
// floats over the page, so its words grow only to xxxLarge, and on a narrow
// screen stop at the last size that fits.
struct TabBar: View {
    @Binding var page: Int
    // search opens the place search.
    let search: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    // sizes is the text sizes to try, biggest first: the reader's own, held at
    // xxxLarge, then each smaller one down to the default.
    static func sizes(for textSize: DynamicTypeSize) -> [DynamicTypeSize] {
        let top = min(textSize, .xxxLarge)
        guard top > .large else { return [.large] }
        return DynamicTypeSize.allCases.filter { $0 >= .large && $0 <= top }.reversed()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Self.sizes(for: textSize), id: \.self) { size in
                bar(size).padding(.horizontal, 8)
            }
        }
        .environment(\.colorScheme, Theme.pageScheme)
        .padding(.bottom, 8)
    }

    // backing is the bar's ground: frosted glass over the sky, and solid paper
    // on a light page, where glass over an ink card turns muddy.
    private var backing: AnyShapeStyle {
        if let light = Theme.active.light { return AnyShapeStyle(light.background) }
        return AnyShapeStyle(.ultraThinMaterial)
    }

    // bar is the whole bar with its words at one text size.
    private func bar(_ size: DynamicTypeSize) -> some View {
        // well is the search circle, which keeps its margin around the symbol.
        let well = 36 + grownSize(16, relativeTo: .callout, at: size)
        return HStack(spacing: 10) {
            HStack(spacing: 2) {
                tab("Forecast", icon: "cloud.sun.fill", tag: 0)
                tab("Radar", icon: "dot.radiowaves.left.and.right", tag: 1)
                tab("Skua", icon: "bird.fill", tag: 2)
            }
            .padding(5)
            .background(backing, in: Capsule())
            .shadow(color: .black.opacity(Theme.isLight ? 0.18 : 0), radius: 8, y: 2)
            Button {
                search()
                Haptics.tick()
            } label: {
                Image(systemName: "magnifyingglass")
                    .typeFont(size: 16, relativeTo: .callout, weight: .semibold)
                    .foregroundStyle(Theme.pageText)
                    .frame(width: well, height: well)
                    .background(backing, in: Circle())
                    .shadow(color: .black.opacity(Theme.isLight ? 0.18 : 0), radius: 8, y: 2)
            }
            .accessibilityShowsLargeContentViewer {
                Label("Search", systemImage: "magnifyingglass")
            }
        }
        .dynamicTypeSize(size)
    }

    // tab is one tab in the pill.
    private func tab(_ label: String, icon: String, tag: Int) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) { page = tag }
            Haptics.tick()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .typeFont(size: 16, relativeTo: .callout, weight: .semibold)
                    .foregroundStyle(page == tag ? Theme.accent : Theme.pageMuted)
                Text(label)
                    .typeFont(size: 10, relativeTo: .caption, weight: .semibold)
                    .foregroundStyle(page == tag ? (Theme.isLight ? Theme.pageText : Theme.accent) : Theme.pageMuted)
                    .fixedSize()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .frame(minWidth: 74, minHeight: 46)
            .background(page == tag ? AnyShapeStyle(Theme.accent.opacity(0.22)) : AnyShapeStyle(.clear), in: Capsule())
        }
        .accessibilityShowsLargeContentViewer {
            Label(label, systemImage: icon)
        }
    }
}

// PhoneHourStrip is the hourly row under the phone's hero: now, then the next
// 23 hours, about seven at a time. It follows the hero's scrubber, and a tap
// pins an hour in the hero until Now is tapped.
struct PhoneHourStrip: View {
    let forecast: Forecast
    @Binding var scrub: Int?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    Button { pick(nil) } label: {
                        HourColumn.now(forecast).grownWidth(52, relativeTo: .caption)
                    }
                    .id(-1)
                    ForEach(forecast.upcomingHours(), id: \.self) { i in
                        Button { pick(i) } label: {
                            HourColumn.hour(forecast, i, selected: scrub == i)
                                .grownWidth(52, relativeTo: .caption)
                        }
                        .id(i)
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
            }
            .onChange(of: scrub) { i in
                withAnimation(.snappy(duration: 0.2)) {
                    proxy.scrollTo(i ?? -1, anchor: .center)
                }
            }
        }
        .padding(.vertical, 2)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .onChange(of: forecast.current.time) { _ in scrub = nil }
    }

    // pick pins an hour in the hero, or returns it to now.
    private func pick(_ i: Int?) {
        guard i != scrub else { return }
        scrub = i
        Haptics.tick()
    }
}
