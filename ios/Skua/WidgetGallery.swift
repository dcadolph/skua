#if DEBUG && os(iOS)
import SwiftUI

// WidgetGallery draws the phone's widgets, its Live Activity, and its
// controls with the app's own views for a debug capture, launched with
// -SkuaShotWidgets. The system draws the real ones on the Lock Screen and
// Home Screen, which a capture cannot reach, so every sheet says it was
// drawn by the app. Each sheet is a PNG at three times its point size in the
// app's tmp folder, under widget-sheets.
@MainActor
enum WidgetGallery {
    // isOn reports whether this launch is a widget capture.
    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-SkuaShotWidgets") }

    // Scene is what the sheets draw: the forecast shown, a second place's
    // forecast, and the moment drawn.
    struct Scene {
        // fc is the shown place's forecast.
        let fc: Forecast
        // place is the shown place's name.
        let place: String
        // other is a saved place's forecast, for the place choice.
        let other: Forecast?
        // otherPlace is the saved place's name.
        let otherPlace: String
        // date is the moment drawn.
        let date: Date
    }

    // dir is where the sheets go.
    static var dir: URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("widget-sheets")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    // run draws every sheet once the forecast is in, then leaves a marker
    // file so the capture script knows it is done.
    static func run(_ store: WeatherStore) async {
        guard isOn, let fc = store.forecast else { return }
        // The saved place is the shot place again, so a recorded shoot needs
        // no second recording.
        let at = store.coordinate
        let other = try? await WeatherKitProvider.forecastWithFallback(lat: at.latitude, lon: at.longitude)
        let date = FixtureReplay.isOn ? Date() : fc.current.time
        let scene = Scene(fc: fc, place: store.placeName, other: other, otherPlace: store.placeName, date: date)
        var n = 0
        n += write(designHome(scene, shape: .rings), "2-rings-home")
        n += write(designHome(scene, shape: .gauges), "2-gauges-home")
        n += write(designLock(scene), "2-lock-designs")
        n += write(tinted(scene), "2-home-tinted")
        n += write(homeBoard(scene), "2-home-board")
        n += write(lockBoard(scene), "2-lock-board")
        n += write(dayTall(scene), "3-extra-large-tall")
        n += write(dayWide(scene), "3-extra-large-wide")
        n += write(places(scene), "3-places")
        n += write(rainActivity(scene), "4-rain-activity")
        n += write(controls(scene), "5-controls")
        n += write(palettes(scene), "6-palettes")
        n += write(clouds(width: 370, height: 280), "7-clouds-phone")
        n += write(clouds(width: 1000, height: 330), "7-clouds-mac", scale: 1)
        n += write(storeHome(scene), "store-home-board")
        n += write(storeLock(scene), "store-lock-board")
        n += write(storeRain(scene), "store-rain-activity")
        try? "\(n)".write(to: dir.appendingPathComponent("done.txt"), atomically: true, encoding: .utf8)
    }

    // write renders a sheet to a PNG, 1 on success.
    static func write(_ sheet: some View, _ name: String, scale: CGFloat = 3) -> Int {
        let r = ImageRenderer(content: sheet.environment(\.colorScheme, .dark))
        r.scale = scale
        guard let data = r.uiImage?.pngData() else { return 0 }
        try? data.write(to: dir.appendingPathComponent(name + ".png"))
        return 1
    }

    // page wraps a sheet: its title, a line on what it shows, and the rows.
    static func page(_ title: String, _ note: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17, weight: .bold))
                Text(note).font(.system(size: 11)).foregroundStyle(.gray)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .padding(18)
        .background(Color(white: 0.07))
        .foregroundStyle(.white)
    }

    // home is a Home Screen tile: the face on the widget's backdrop, clipped
    // to the widget's corners.
    static func home(_ size: PhoneWidgetSize, @ViewBuilder _ face: () -> some View) -> some View {
        let s = size.points
        return face()
            .frame(width: s.width, height: s.height)
            .background(WidgetBackdrop())
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // lock is a Lock Screen slot drawn over a stand-in wallpaper.
    static func lock(_ size: PhoneWidgetSize, @ViewBuilder _ face: () -> some View) -> some View {
        let s = size.points
        return face()
            .font(.system(size: 15, weight: .semibold))
            .frame(width: s.width, height: s.height)
    }

    // zoned draws a tile on the clock of another place, the way the widget
    // sets its place's zone before it draws, and hands back the picture.
    static func zoned(_ fc: Forecast, _ size: PhoneWidgetSize, @ViewBuilder _ face: () -> some View) -> some View {
        let keep = PlaceClock.zone
        PlaceClock.zone = PlaceClock.inferred(fc) ?? keep
        defer { PlaceClock.zone = keep }
        let r = ImageRenderer(content: home(size, face).environment(\.colorScheme, .dark))
        r.scale = 3
        let img = r.uiImage ?? UIImage()
        return Image(uiImage: img).resizable().frame(width: size.points.width, height: size.points.height)
    }

    // label is a small caption under a tile.
    static func label(_ text: String) -> some View {
        Text(text).font(.system(size: 10)).foregroundStyle(.gray).lineLimit(1)
    }

    // designs are the designs a shape's sheet shows: the saved ones, then
    // the ready-made ones.
    static func designs(_ shape: PhoneDesignShape) -> [SavedDesign] {
        PhoneDesigns.own(shape, saved: DesignStore.saved()) + PhoneDesigns.ready(shape)
    }

    // designHome shows a shape's designs on the Home Screen, in full color.
    static func designHome(_ s: Scene, shape: PhoneDesignShape) -> some View {
        let list = designs(shape).filter { $0.design.template != .cornerGauge }.prefix(shape == .rings ? 9 : 10)
        return page(shape == .rings ? "Skua rings on the Home Screen" : "Skua gauges on the Home Screen",
                    "Drawn by the app's widget views at the widget's size, \(s.place) forecast. Designs made in the builder come first.") {
            ForEach(Array(list), id: \.id) { d in
                HStack(alignment: .top, spacing: 16) {
                    if shape == .rings {
                        VStack(alignment: .leading, spacing: 4) {
                            home(.small) { DesignWidgetFace(design: d, fc: s.fc, place: s.place, here: true, date: s.date, size: .small) }
                            label("Small")
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        home(.medium) { DesignWidgetFace(design: d, fc: s.fc, place: s.place, here: true, date: s.date, size: .medium) }
                        label("Medium, \(d.isPreset ? "ready-made" : "made in the builder")")
                    }
                }
            }
        }
    }

    // designLock shows every shape's designs in the Lock Screen slots.
    static func designLock(_ s: Scene) -> some View {
        let rings = Array(designs(.rings).prefix(12))
        let gauges = Array(designs(.gauges).prefix(8))
        let lines = Array(designs(.line))
        return page("Designs on the Lock Screen",
                    "Drawn by the app at Lock Screen sizes in white, the way the Lock Screen shows widgets. The Lock Screen tints them to match the wallpaper.") {
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(86), spacing: 10), count: 6), alignment: .leading, spacing: 12) {
                    ForEach(rings, id: \.id) { d in
                        VStack(spacing: 4) {
                            lock(.circular) { DesignWidgetFace(design: d, fc: s.fc, place: s.place, date: s.date, size: .circular, look: .vibrantLook) }
                            Text(d.name).font(.system(size: 10)).foregroundStyle(.gray)
                                .multilineTextAlignment(.center).lineLimit(2).frame(width: 86, height: 26, alignment: .top)
                        }
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(180), spacing: 12), count: 3), alignment: .leading, spacing: 12) {
                    ForEach(gauges, id: \.id) { d in
                        VStack(alignment: .leading, spacing: 4) {
                            lock(.rectangular) { DesignWidgetFace(design: d, fc: s.fc, place: s.place, date: s.date, size: .rectangular, look: .vibrantLook) }
                            label(d.name)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(lines, id: \.id) { d in
                        HStack(spacing: 12) {
                            lock(.inline) { DesignWidgetFace(design: d, fc: s.fc, place: s.place, date: s.date, size: .inline, look: .vibrantLook) }
                            label(d.name)
                        }
                    }
                }
            }
            .padding(14)
            .background(Wallpaper())
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
    }

    // tinted shows designs on a tinted Home Screen, where the system colors
    // the accent parts and turns the rest white.
    static func tinted(_ s: Scene) -> some View {
        let picks = Array(designs(.rings).prefix(2)) + Array(designs(.gauges).prefix(2))
        let tints: [Color] = [Color(red: 0.55, green: 0.8, blue: 1), Color(red: 1, green: 0.7, blue: 0.4)]
        return page("Tinted Home Screen",
                    "Drawn by the app: the parts the system tints are painted in the tint, the rest in white, on a dark tinted backdrop. An imitation of the system's tinting.") {
            ForEach(tints.indices, id: \.self) { t in
                HStack(spacing: 14) {
                    ForEach(picks, id: \.id) { d in
                        let size: PhoneWidgetSize = d.design.template.family == .rectangular ? .medium : .small
                        DesignWidgetFace(design: d, fc: s.fc, place: s.place, here: true, date: s.date, size: size,
                                         look: .tinted(tints[t]))
                            .foregroundStyle(.white)
                            .frame(width: size.points.width, height: size.points.height)
                            .background(tints[t].opacity(0.16).background(Color(white: 0.1)))
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                }
            }
        }
    }

    // homeBoard lays several design widgets out like a Home Screen.
    static func homeBoard(_ s: Scene) -> some View {
        let r = designs(.rings).filter { $0.design.template != .cornerGauge }
        let g = designs(.gauges)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Drawn by the app, laid out like a Home Screen. Not a screenshot of the Home Screen.")
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.7))
            HStack(spacing: 24) {
                home(.small) { DesignWidgetFace(design: r[0], fc: s.fc, place: s.place, here: true, date: s.date, size: .small) }
                if let o = s.other {
                    zoned(o, .small) { DesignWidgetFace(design: r[min(2, r.count - 1)], fc: o, place: s.otherPlace, date: o.current.time, size: .small) }
                }
            }
            home(.medium) { DesignWidgetFace(design: g[0], fc: s.fc, place: s.place, here: true, date: s.date, size: .medium) }
            home(.medium) { DesignWidgetFace(design: r[min(1, r.count - 1)], fc: s.fc, place: s.place, here: true, date: s.date, size: .medium) }
        }
        .padding(19)
        .frame(width: 402)
        .background(Wallpaper())
        .foregroundStyle(.white)
    }

    // palettes draws the same small and medium widgets in every palette, one
    // row each, for choosing palette colors.
    static func palettes(_ s: Scene) -> some View {
        let r = designs(.rings).filter { $0.design.template != .cornerGauge }
        let g = designs(.gauges)
        return page("Palettes", "The same widgets in each palette, and the UV card's 11. Data colors never change.") {
            ForEach(Palette.all, id: \.id) { p in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center) {
                        label(p.name)
                        Spacer(minLength: 8)
                        uvExtreme(p)
                    }
                    .frame(width: PhoneWidgetSize.small.points.width + 14 + PhoneWidgetSize.medium.points.width)
                    HStack(alignment: .top, spacing: 14) {
                        home(.small) { DesignWidgetFace(design: r[0], fc: s.fc, place: s.place, here: true, date: s.date, size: .small) }
                        home(.medium) { DesignWidgetFace(design: g[0], fc: s.fc, place: s.place, here: true, date: s.date, size: .medium) }
                    }
                }
                .environment(\.palette, p)
            }
        }
    }

    // cloudStates are the skies the clouds sheet draws: a name, the condition,
    // and the cloud cover percent.
    static let cloudStates: [(name: String, condition: String, percent: Int)] = [
        ("Clear, 0%", "Clear", 0),
        ("Partly cloudy, 30%", "Partly Cloudy", 30),
        ("Mostly cloudy, 70%", "Mostly Cloudy", 70),
        ("Overcast, 95%", "Cloudy", 95),
        ("Fog, 60%", "Foggy", 60),
        ("Rain", "Rain", 100),
        ("Storm", "Thunderstorms", 100),
        ("Snow", "Snow", 100),
    ]

    // clouds draws the hero sky in every cloud state, day and night, at one
    // hero size, for checking how cover reads on the phone and the Mac.
    static func clouds(width: CGFloat, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Clouds, \(Int(width)) by \(Int(height)) points").font(.system(size: 17, weight: .bold))
                Text("The hero sky at each cloud cover, day on the left and night on the right.")
                    .font(.system(size: 11)).foregroundStyle(.gray)
            }
            ForEach(cloudStates, id: \.name) { state in
                VStack(alignment: .leading, spacing: 6) {
                    label(state.name)
                    HStack(spacing: 14) {
                        ForEach([true, false], id: \.self) { day in
                            HeroScene(
                                scene: SkyScene.from(condition: state.condition, isDay: day),
                                dayFraction: day ? 0.5 : -0.5,
                                cover: SkyCover.from(condition: state.condition, percent: state.percent))
                            .frame(width: width, height: height)
                            .clipShape(RoundedRectangle(cornerRadius: 24))
                        }
                    }
                }
            }
        }
        .padding(20)
        .background(Wallpaper())
        .foregroundStyle(.white)
    }

    // uvExtreme is the UV card's reading at 11, Extreme, as the card draws it:
    // the number in the shared UV scale's color on the palette's card surface.
    static func uvExtreme(_ p: Palette) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("11")
                .font(.system(size: 22, weight: .semibold, design: .serif))
                .foregroundStyle(MetricReader.uvColor(11))
            Text("UV, Extreme")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(p.text)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 9))
    }

    // lockBoard lays design widgets out like a Lock Screen: the line over
    // the clock, and the round and wide slots under it.
    static func lockBoard(_ s: Scene) -> some View {
        let r = designs(.rings)
        let g = designs(.gauges)
        let l = designs(.line)
        return VStack(spacing: 6) {
            Text("Drawn by the app, laid out like a Lock Screen. Not a screenshot of the Lock Screen.")
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.7))
                .padding(.bottom, 30)
            lock(.inline) { DesignWidgetFace(design: l[0], fc: s.fc, place: s.place, date: s.date, size: .inline, look: .vibrantLook) }
            Text(s.date.placeHourMinute)
                .font(.system(size: 96, weight: .semibold, design: .rounded))
            HStack(spacing: 12) {
                lock(.circular) { DesignWidgetFace(design: r[0], fc: s.fc, place: s.place, date: s.date, size: .circular, look: .vibrantLook) }
                lock(.circular) { DesignWidgetFace(design: r[min(7, r.count - 1)], fc: s.fc, place: s.place, date: s.date, size: .circular, look: .vibrantLook) }
                lock(.rectangular) { DesignWidgetFace(design: g[0], fc: s.fc, place: s.place, date: s.date, size: .rectangular, look: .vibrantLook) }
            }
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(.top, 24)
        .frame(width: 402, height: 400)
        .background(Wallpaper())
        .foregroundStyle(.white)
    }
}

extension WidgetGallery {
    // dayTall shows the tall extra large widget for the phone's own place and
    // for a saved place.
    static func dayTall(_ s: Scene) -> some View {
        page("Skua, extra large, tall",
             "Drawn by the app's widget view at the iPhone's extra large size from iOS 27. Left follows the phone's location (\(s.place)), right a saved place (\(s.otherPlace)).") {
            HStack(alignment: .top, spacing: 18) {
                home(.extraLargePortrait) { DayFace(fc: s.fc, place: s.place, here: true, date: s.date, size: .extraLargePortrait) }
                if let o = s.other {
                    zoned(o, .extraLargePortrait) { DayFace(fc: o, place: s.otherPlace, date: o.current.time, size: .extraLargePortrait) }
                }
            }
        }
    }

    // dayWide shows the wide extra large widget the Mac offers.
    static func dayWide(_ s: Scene) -> some View {
        page("Skua, extra large, wide",
             "Drawn by the app's widget view at the Mac's extra large size, \(s.place) forecast.") {
            home(.extraLarge) { DayFace(fc: s.fc, place: s.place, here: true, date: s.date, size: .extraLarge) }
        }
    }

    // places shows widgets set to different places side by side, and the
    // place list the widget editor offers.
    static func places(_ s: Scene) -> some View {
        let ring = PhoneDesigns.resolve("preset.c.temp-rain", shape: .rings, saved: [])
        let gauge = PhoneDesigns.resolve("preset.r.rain-humidity-uv", shape: .gauges, saved: [])
        let o = s.other ?? s.fc
        return page("A place for each widget",
                    "Drawn by the app. Each widget is set to its own place in the widget editor: the phone's location, or any place saved in Skua.") {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    home(.small) { DesignWidgetFace(design: ring, fc: s.fc, place: s.place, here: true, date: s.date, size: .small) }
                    label("Place: Current location")
                }
                VStack(alignment: .leading, spacing: 4) {
                    zoned(o, .small) { DesignWidgetFace(design: ring, fc: o, place: s.otherPlace, date: o.current.time, size: .small) }
                    label("Place: \(s.otherPlace)")
                }
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    home(.medium) { DesignWidgetFace(design: gauge, fc: s.fc, place: s.place, here: true, date: s.date, size: .medium) }
                    label("Place: Current location")
                }
                VStack(alignment: .leading, spacing: 4) {
                    zoned(o, .medium) { DesignWidgetFace(design: gauge, fc: o, place: s.otherPlace, date: o.current.time, size: .medium) }
                    label("Place: \(s.otherPlace)")
                }
            }
        }
    }
}

extension WidgetGallery {
    // rainActivity shows the rain countdown's Lock Screen view before the
    // rain, while it falls, and once stale, beside the Dynamic Island's
    // expanded view and the small view the watch Smart Stack shows.
    static func rainActivity(_ s: Scene) -> some View {
        let start = rainStart(s)
        var stopping = start
        stopping.phase = .stops
        stopping.target = start.stop ?? start.target.addingTimeInterval(900)
        stopping.asOf = start.target
        return page("Rain countdown",
                    "Drawn by the app's Live Activity views with the \(s.place) recording, rain starting \(start.target.placeTime). The Dynamic Island's compact view is a real simulator screenshot in the same folder.") {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array([(start, false, "Lock Screen, before the rain", s.date),
                                   (stopping, false, "Lock Screen, while it falls", stopping.asOf),
                                   (start, true, "Lock Screen, stale: no fresh forecast", s.date)].enumerated()), id: \.offset) { _, row in
                        VStack(alignment: .leading, spacing: 4) {
                            RainLockView(place: s.place, state: row.0, stale: row.1)
                                .environment(\.rainStill, row.3)
                                .frame(width: 374)
                                .background(lockBack, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                            label(row.2)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top) {
                            RainIslandParts.expandedLeading(start)
                            Spacer()
                            RainIslandParts.expandedTrailing(start, stale: false)
                        }
                        .padding(.top, 14)
                        RainIslandParts.expandedBottom(start, place: s.place, stale: false)
                            .padding(.bottom, 16)
                    }
                    .padding(.horizontal, 18)
                    .frame(width: 371)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 44, style: .continuous))
                    .foregroundStyle(.white)
                    label("Dynamic Island, held open")
                    HStack(spacing: 0) {
                        RainIslandParts.leading(start).padding(.leading, 14)
                        Spacer()
                        RainIslandParts.trailing(start, stale: false).padding(.trailing, 14)
                    }
                    .frame(width: 250, height: 37)
                    .background(Color.black, in: Capsule())
                    label("Dynamic Island, compact")
                    RainSmallView(state: start, stale: false)
                        .frame(width: 180)
                        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    label("Small, as the watch Smart Stack shows it")
                }
            }
            .environment(\.rainStill, s.date)
        }
    }
}

extension WidgetGallery {
    // rainStart is the countdown the scene's forecast plans, or a sample
    // rain due in 25 minutes when the forecast is dry.
    static func rainStart(_ s: Scene) -> RainActivity.State {
        RainActivity.plan(s.fc, now: s.date)
            ?? RainActivity.State(phase: .starts, word: "Rain", target: s.date.addingTimeInterval(1500), stop: nil, asOf: s.date)
    }

    // lockBack is the backing the Lock Screen gives a Live Activity.
    static let lockBack = Color(red: 0.06, green: 0.08, blue: 0.13).opacity(0.92)
}

// The store screens fill a whole 402 by 874 point screen with no caption,
// for the App Store frames shoot.sh builds. They draw the widget target's
// own views over the stand-in wallpaper.
extension WidgetGallery {
    // screen is the 402 by 874 point screen the store screens fill.
    static let screen = CGSize(width: 402, height: 874)

    // storeHome lays design widgets out like a Home Screen.
    static func storeHome(_ s: Scene) -> some View {
        let r = designs(.rings).filter { $0.design.template != .cornerGauge }
        let g = designs(.gauges)
        return VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 24) {
                home(.small) { DesignWidgetFace(design: r[0], fc: s.fc, place: s.place, here: true, date: s.date, size: .small) }
                home(.small) { DesignWidgetFace(design: r[min(2, r.count - 1)], fc: s.fc, place: s.place, here: true, date: s.date, size: .small) }
            }
            home(.medium) { DesignWidgetFace(design: g[0], fc: s.fc, place: s.place, here: true, date: s.date, size: .medium) }
            home(.medium) { DesignWidgetFace(design: r[min(1, r.count - 1)], fc: s.fc, place: s.place, here: true, date: s.date, size: .medium) }
            home(.medium) { DesignWidgetFace(design: g[min(1, g.count - 1)], fc: s.fc, place: s.place, here: true, date: s.date, size: .medium) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 19)
        .padding(.top, 80)
        .frame(width: screen.width, height: screen.height)
        .background(Wallpaper())
        .foregroundStyle(.white)
    }

    // storeLock lays design widgets out like a Lock Screen: the line over
    // the clock, and the round and wide slots under it.
    static func storeLock(_ s: Scene) -> some View {
        let r = designs(.rings)
        let g = designs(.gauges)
        let l = designs(.line)
        return VStack(spacing: 6) {
            lockClock(s, line: l[0])
            HStack(spacing: 12) {
                lock(.circular) { DesignWidgetFace(design: r[0], fc: s.fc, place: s.place, date: s.date, size: .circular, look: .vibrantLook) }
                lock(.circular) { DesignWidgetFace(design: r[min(7, r.count - 1)], fc: s.fc, place: s.place, date: s.date, size: .circular, look: .vibrantLook) }
                lock(.rectangular) { DesignWidgetFace(design: g[0], fc: s.fc, place: s.place, date: s.date, size: .rectangular, look: .vibrantLook) }
            }
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(.top, 80)
        .frame(width: screen.width, height: screen.height)
        .background(Wallpaper())
        .foregroundStyle(.white)
    }

    // storeRain shows the rain countdown's Live Activity on a Lock Screen,
    // under the line and the clock.
    static func storeRain(_ s: Scene) -> some View {
        VStack(spacing: 6) {
            lockClock(s, line: designs(.line)[0])
            Spacer(minLength: 0)
            RainLockView(place: s.place, state: rainStart(s), stale: false)
                .environment(\.rainStill, s.date)
                .frame(width: 374)
                .background(lockBack, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.bottom, 150)
        }
        .padding(.top, 80)
        .frame(width: screen.width, height: screen.height)
        .background(Wallpaper())
        .foregroundStyle(.white)
    }

    // lockClock is the Lock Screen's line widget over the clock.
    static func lockClock(_ s: Scene, line: SavedDesign) -> some View {
        VStack(spacing: 6) {
            lock(.inline) { DesignWidgetFace(design: line, fc: s.fc, place: s.place, date: s.date, size: .inline, look: .vibrantLook) }
            Text(s.date.placeHourMinute)
                .font(.system(size: 96, weight: .semibold, design: .rounded))
        }
    }
}

extension WidgetGallery {
    // controls shows the two Control Center buttons as the app's own
    // labels, the weather button fresh and with no recent forecast.
    static func controls(_ s: Scene) -> some View {
        let snap = ControlSnapshot.make(s.fc, place: s.place, imperial: imperialUnits(), now: s.date)
        let fresh = ControlSnapshot.label(snap, now: s.date)
        let old = ControlSnapshot.label(snap, now: s.date.addingTimeInterval(4 * 3600))
        return page("Control Center",
                    "Drawn by the app in the shape of Control Center buttons, with the labels the controls read. Not a screenshot of Control Center.") {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    controlTile(ControlSnapshot.Label(title: "Skua radar", subtitle: "", symbol: "cloud.rain.fill"), wide: false)
                    label("Radar button, small")
                }
                VStack(alignment: .leading, spacing: 4) {
                    controlTile(fresh, wide: true)
                    label("Weather button, \(s.place) forecast")
                }
                VStack(alignment: .leading, spacing: 4) {
                    controlTile(old, wide: true)
                    label("Weather button, no forecast in 3 hours")
                }
            }
            .padding(20)
            .background(LinearGradient(colors: [Color(red: 0.18, green: 0.2, blue: 0.28), Color(red: 0.1, green: 0.1, blue: 0.16)],
                                       startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
    }

    // controlTile draws one control in Control Center's shape: a round
    // symbol well, and the title and subtitle beside it when wide.
    static func controlTile(_ l: ControlSnapshot.Label, wide: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: l.symbol)
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 22))
                .frame(width: 46, height: 46)
                .background(Color.white.opacity(0.16), in: Circle())
            if wide {
                VStack(alignment: .leading, spacing: 1) {
                    Text(l.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(l.subtitle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(wide ? 10 : 12)
        .frame(width: wide ? 166 : 70, height: 70)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .foregroundStyle(.white)
    }
}

// WidgetBackdrop is the ember sky the Home Screen widgets draw on.
struct WidgetBackdrop: View {
    // palette is the palette the drawn widget uses.
    @Environment(\.palette) private var palette
    var body: some View {
        LinearGradient(colors: [palette.sky, palette.ground],
                       startPoint: .topTrailing, endPoint: .bottomLeading)
    }
}

// Wallpaper is a plain stand-in wallpaper for the board drawings.
struct Wallpaper: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.13, green: 0.17, blue: 0.32), Color(red: 0.22, green: 0.12, blue: 0.28)],
                       startPoint: .top, endPoint: .bottom)
    }
}
#endif
