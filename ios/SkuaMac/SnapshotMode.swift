#if DEBUG
import AppKit
import CoreLocation
import MapKit
import SwiftUI

// SnapshotMode renders the dashboard off-screen to PNG files for design
// review, in debug builds only. It loads a public place, never a saved one,
// never starts iCloud sync or the calendar, and quits when done. Launch the
// binary with -SkuaSnapshot, plus -skua.plans x so the saved
// plans read as empty. Saved places are never read during a capture. Add
// -SkuaShotLat, -SkuaShotLon, and -SkuaShotName to pin the place, Tokyo by
// default, -SkuaShotPreset with a preset id, e.g. full, to show that preset in
// place of the saved layout, -SkuaShotWidth to render only the dashboard at
// that width, -SkuaShotHeight tall, and -SkuaShotFixture with a name to
// replay one saved day (see ShotFixture). -SkuaShotEvent renders the first
// calendar event's sheet alone at each width in its comma list,
// -SkuaShotAsk renders the cards of a first launch alone,
// -SkuaShotScrub shows the hour at that index of the forecast as the
// dashboard does under the pointer, and -SkuaShotScale sets the pixels per
// point of every render, the window's own by default.
enum SnapshotMode {
    // isOn reports whether this launch is a snapshot run.
    static var isOn: Bool {
        ProcessInfo.processInfo.arguments.contains("-SkuaSnapshot")
    }

    // sampleEvents stands in for the calendar so the places pane shows its
    // agenda: one under way, one later today, and a few across the week.
    // A fixture's events.json replaces them.
    static var sampleEvents: [CalEvent] {
        if let fixtureEvents { return fixtureEvents }
        let now = Date()
        let day = Calendar.current.startOfDay(for: now)
        func at(_ h: Double, _ dayOffset: Double = 0) -> Date {
            day.addingTimeInterval(dayOffset * 86400 + h * 3600)
        }
        return [
            CalEvent(id: "s1", title: "Dentist", start: now.addingTimeInterval(-600), end: now.addingTimeInterval(1800), location: nil),
            CalEvent(id: "s2", title: "Pickup from soccer practice", start: now.addingTimeInterval(5400), end: now.addingTimeInterval(9000), location: nil),
            CalEvent(id: "s3", title: "Farmers market", start: at(7, 1), end: at(8, 1), location: nil),
            CalEvent(id: "s4", title: "Early swim practice before school", start: at(7.25, 1), end: at(8.5, 1), location: nil),
            CalEvent(id: "s5", title: "Lunch downtown", start: at(12, 1), end: at(13, 1), location: nil),
            CalEvent(id: "s6", title: "Team standup", start: at(9, 2), end: at(9.5, 2), location: nil),
            CalEvent(id: "s7", title: "Piano lesson", start: at(16.5, 3), end: at(17.5, 3), location: nil),
            CalEvent(id: "s8", title: "Dinner with friends", start: at(19, 5), end: at(21, 5), location: nil),
        ]
    }

    // fixtureEvents is the fixture's sample calendar, nil when it has none.
    private static let fixtureEvents = ShotFixture.events()

    // artOverride is the Bonxie picture -SkuaShotArt names, e.g. BonxieNight,
    // to show in place of the weather's own.
    static var artOverride: String? {
        guard isOn else { return nil }
        return UserDefaults.standard.string(forKey: "SkuaShotArt")
    }

    // dayOverride is the sun's progress -SkuaShotDay gives, from 0 at sunrise
    // to 1 at sunset, outside that for night.
    static var dayOverride: Double? {
        guard isOn, let s = UserDefaults.standard.string(forKey: "SkuaShotDay") else { return nil }
        return Double(s)
    }

    // scrubOverride is the forecast hour -SkuaShotScrub names, shown as if
    // the pointer rested on it.
    static var scrubOverride: Int? {
        guard isOn, let s = UserDefaults.standard.string(forKey: "SkuaShotScrub") else { return nil }
        return Int(s)
    }

    // scale is the pixels per point -SkuaShotScale gives, nil for the
    // window's own.
    private static var scale: CGFloat? {
        let s = UserDefaults.standard.double(forKey: "SkuaShotScale")
        return s > 0 ? CGFloat(s) : nil
    }

    // shotPlace is the public place every capture shows: the coordinate
    // -SkuaShotLat and -SkuaShotLon give, labeled by -SkuaShotName, else Tokyo.
    // A capture never shows a saved place, which may be personal.
    static var shotPlace: (coord: CLLocationCoordinate2D, name: String) {
        let name = argument("-SkuaShotName")
        if let lat = argument("-SkuaShotLat").flatMap(Double.init),
            let lon = argument("-SkuaShotLon").flatMap(Double.init),
            (-90...90).contains(lat), (-180...180).contains(lon) {
            return (CLLocationCoordinate2D(latitude: lat, longitude: lon),
                    name ?? String(format: "%.2f, %.2f", lat, lon))
        }
        return (CLLocationCoordinate2D(latitude: 35.68, longitude: 139.69), name ?? "Tokyo")
    }

    // argument is the launch argument right after flag. It reads the raw
    // arguments, because the defaults system takes a negative number such as a
    // western longitude for a new flag and drops it.
    private static func argument(_ flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    // switchPlace is the second public place the window capture moves to, to
    // check the radar map follows a change of place.
    private static let switchPlace = (coord: CLLocationCoordinate2D(latitude: 51.51, longitude: -0.13), name: "London")

    // windowShotOn reports whether this launch captures the real window.
    static var windowShotOn: Bool {
        ProcessInfo.processInfo.arguments.contains("-SkuaWindowShot")
    }

    // presetComponents is the preset layout named by -SkuaShotPreset, built
    // once, so a capture can show any preset without touching the saved layout.
    static let presetComponents: [ComponentInstance]? = {
        guard let id = UserDefaults.standard.string(forKey: "SkuaShotPreset") else { return nil }
        return layoutPresets.first { $0.id == id }?.build()
    }()

    // runWindowShot loads the shot place into the real main window at a fixed
    // size, captures it on each page, prints the file paths, and exits. A
    // window's own process may capture it without screen recording permission.
    @MainActor
    static func runWindowShot() {
        TestRun.isOn = true
        let c = MacController.shared
        let place = shotPlace
        c.store.use(place.coord, name: place.name)
        Task {
            await c.load()
            try? await Task.sleep(for: .seconds(2))
            if ProcessInfo.processInfo.arguments.contains("-SkuaShotNoSidebar") {
                MacNavigation.shared.columns = .detailOnly
            }
            // Map views stop drawing while their window is covered, so the
            // window comes to the front before any capture.
            NSApp.activate(ignoringOtherApps: true)
            mainWindow?.orderFrontRegardless()
            // -SkuaShotWidth sets the window width, 1500 by default.
            let width = UserDefaults.standard.double(forKey: "SkuaShotWidth")
            mainWindow?.setFrame(CGRect(x: 80, y: 80, width: width > 0 ? width : 1500, height: 1000), display: true)
            try? await Task.sleep(for: .seconds(3))
            for page in MacPage.allCases {
                MacNavigation.shared.page = page
                try? await Task.sleep(for: .seconds(page == .radar ? 20 : 4))
                shoot(name: "real-\(page.rawValue.lowercased())")
            }
            // A map snapshot shows whether MapKit serves base tiles at all.
            let opts = MKMapSnapshotter.Options()
            opts.region = MKCoordinateRegion(
                center: place.coord, span: MKCoordinateSpan(latitudeDelta: 5.5, longitudeDelta: 5.5))
            opts.size = CGSize(width: 600, height: 400)
            if let snap = try? await MKMapSnapshotter(options: opts).start(),
                let tiff = snap.image.tiffRepresentation,
                let rep = NSBitmapImageRep(data: tiff) {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("skua-real-mapcheck.png")
                try? rep.representation(using: .png, properties: [:])?.write(to: url)
                print(url.path)
            } else {
                print("map snapshot failed")
            }
            // Switch places on the radar page to check the map follows.
            MacNavigation.shared.page = .radar
            c.pick(switchPlace.coord, name: switchPlace.name)
            try? await Task.sleep(for: .seconds(15))
            shoot(name: "real-radar-switched")
            exit(0)
        }
    }

    // mainWindow is the dashboard window, the one titled window. It need not
    // be showing yet: a launch that restores a closed window leaves it hidden
    // until the capture orders it front.
    @MainActor
    private static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.styleMask.contains(.titled) }
    }

    // shoot writes the main window, as the window server composites it, to a
    // PNG in the app's temporary folder.
    @MainActor
    private static func shoot(name: String) {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let window = mainWindow,
            let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")
        else {
            print("no window or capture call")
            return
        }
        print("\(name) visible: \(window.occlusionState.contains(.visible))")
        let capture = unsafeBitCast(sym, to: Capture.self)
        // Include only this window, and ignore its shadow.
        guard let image = capture(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?.takeRetainedValue()
        else {
            print("capture returned nothing")
            return
        }
        let rep = NSBitmapImageRep(cgImage: image)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("skua-\(name).png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print(url.path)
    }

    // run loads the shot place, renders each view, prints the file paths, and
    // exits. -SkuaShotName alone relabels it, to try a long name.
    @MainActor
    static func run() {
        NSApp.setActivationPolicy(.prohibited)
        TestRun.isOn = true
        MacNavigation.shared.columns = .all
        let c = MacController.shared
        let place = shotPlace
        // -SkuaShotAsk renders the dashboard with each place card in turn, before
        // any forecast is loaded, then with the alerts card and the calendar row.
        if ProcessInfo.processInfo.arguments.contains("-SkuaShotAsk") {
            Task {
                for (card, name) in [(PlaceCard.ask, "ask"), (.off, "off"), (.lost, "lost")] {
                    await render(
                        MacForecastView().environment(\.asks, AskBoard(ask: .place(card)))
                            .preferredColorScheme(Theme.pageScheme),
                        width: 1060, height: 700, name: "place-\(name)")
                }
                await render(
                    VStack(spacing: 2) {
                        PlaceRow(name: "My Location", mine: true, glance: nil, seeking: true, active: false)
                        PlaceRow(name: "My Location", mine: true, glance: nil, waits: false, active: false)
                    }
                    .background(Theme.surface),
                    width: 280, height: 120, name: "row-looking")
                c.store.use(place.coord, name: place.name)
                await c.load()
                for (ask, name) in [(Ask.alerts, "alerts"), (.calendar, "calendar")] {
                    await render(
                        MacForecastView().environment(\.asks, AskBoard(ask: ask))
                            .preferredColorScheme(Theme.pageScheme),
                        width: 1100, height: 2200, name: "ask-\(name)")
                }
                exit(0)
            }
            return
        }
        c.store.use(place.coord, name: place.name)
        Task {
            await c.load()
            try? await Task.sleep(for: .seconds(3))
            // -SkuaShotToolbar renders the titled window, toolbar included, at
            // each width in its comma list.
            if let widths = UserDefaults.standard.string(forKey: "SkuaShotToolbar") {
                for w in widths.split(separator: ",").compactMap({ Double($0) }) {
                    await renderTitled(width: w, height: 260, name: "toolbar-\(Int(w))")
                }
                exit(0)
            }
            // -SkuaShotSidebar renders the places pane alone, after a pause so the
            // place glances arrive.
            if ProcessInfo.processInfo.arguments.contains("-SkuaShotSidebar") {
                try? await Task.sleep(for: .seconds(4))
                await render(
                    PlacesPane(selection: .constant(.here)).preferredColorScheme(Theme.pageScheme),
                    width: 250, height: 1060, name: "sidebar")
                exit(0)
            }
            // -SkuaShotEvent renders the sheet of the first calendar event the
            // forecast can grade, at each width in its comma list.
            if let widths = UserDefaults.standard.string(forKey: "SkuaShotEvent") {
                try? await Task.sleep(for: .seconds(3))
                if let fc = c.store.forecast,
                    let (event, verdict) = sampleEvents.lazy
                        .compactMap({ e in gradeEvent(fc, event: e).map { (e, $0) } }).first {
                    for w in widths.split(separator: ",").compactMap({ Double($0) }) {
                        await render(
                            EventMomentSheet(
                                event: event, verdict: verdict, forecast: fc,
                                notes: c.store.eventNotes["e-" + event.id] ?? [], placeName: c.store.placeName),
                            width: w, height: 1100, name: "event-\(Int(w))")
                    }
                } else {
                    print("no event to grade")
                }
                exit(0)
            }
            // -SkuaShotWidth renders the dashboard alone at that width, and
            // -SkuaShotHeight at that height, 2200 by default.
            let only = UserDefaults.standard.double(forKey: "SkuaShotWidth")
            if only > 0 {
                let tall = UserDefaults.standard.double(forKey: "SkuaShotHeight")
                await render(
                    MacForecastView().preferredColorScheme(Theme.pageScheme), width: only,
                    height: tall > 0 ? tall : 2200, name: "forecast-\(Int(only))")
                exit(0)
            }
            await render(MacForecastView().preferredColorScheme(Theme.pageScheme), width: 1100, height: 2200, name: "forecast")
            await render(MacForecastView().preferredColorScheme(Theme.pageScheme), width: 1580, height: 1800, name: "forecast-wide")
            await render(MacForecastView().preferredColorScheme(Theme.pageScheme), width: 640, height: 1300, name: "forecast-narrow")
            await render(MacRootView().preferredColorScheme(Theme.pageScheme), width: 1500, height: 1000, name: "window")
            await render(MenuBarPanel().preferredColorScheme(.dark), width: 360, height: 560, name: "menubar")
            MacNavigation.shared.page = .bonxie
            await render(MacRootView().preferredColorScheme(Theme.pageScheme), width: 1500, height: 1000, name: "bonxie")
            MacNavigation.shared.page = .radar
            await render(MacRootView().preferredColorScheme(Theme.pageScheme), width: 1500, height: 1000, name: "radar", settle: 8)
            await render(
                SettingsSheet(
                    style: c.style, forecastSource: c.store.forecast?.source, location: c.location,
                    alerts: c.alerts, calendar: c.calendar) {}
                    .preferredColorScheme(Theme.pageScheme),
                width: 520, height: 680, name: "settings")
            await render(
                MacPlaceSheet(places: c.places, initialQuery: "Portland") { _, _ in } onMyLocation: {}
                    .background(Color(nsColor: .windowBackgroundColor))
                    .preferredColorScheme(Theme.pageScheme),
                width: 460, height: 440, name: "places", settle: 6)
            await render(LayoutSheet(layout: c.layout).preferredColorScheme(Theme.pageScheme), width: 520, height: 620, name: "layout")
            exit(0)
        }
    }

    // renderTitled hosts the main window's view in a titled window that is
    // never shown, bridging its toolbar and title into the window, and writes
    // the window's frame view, title bar included, as a PNG.
    @MainActor
    private static func renderTitled(width: CGFloat, height: CGFloat, name: String) async {
        let rect = CGRect(x: -20000, y: -20000, width: width, height: height)
        let host = NSHostingView(rootView: MacRootView().preferredColorScheme(Theme.pageScheme))
        host.sceneBridgingOptions = [.toolbars, .title]
        let window = NSWindow(
            contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.contentView = host
        window.appearance = NSAppearance(named: Theme.isLight ? .aqua : .darkAqua)
        window.setFrame(rect, display: false)
        try? await Task.sleep(for: .seconds(3))
        guard let frame = host.superview else { return }
        frame.layoutSubtreeIfNeeded()
        guard let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { return }
        frame.cacheDisplay(in: frame.bounds, to: rep)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("skua-\(name).png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print(url.path)
        window.close()
    }

    // render hosts a view in an off-screen window, lets it settle with the main
    // thread free so its tasks can run, and writes it as a PNG in the app's temporary folder.
    @MainActor
    private static func render<V: View>(
        _ view: V, width: CGFloat, height: CGFloat, name: String, settle: Double = 2
    ) async {
        let rect = CGRect(x: -20000, y: -20000, width: width, height: height)
        let host = NSHostingView(rootView: view.frame(width: width, height: height))
        let window = ShotWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.appearance = NSAppearance(named: Theme.isLight ? .aqua : .darkAqua)
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .seconds(settle))
        guard let rep = bitmap(host) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("skua-\(name).png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print(url.path)
        window.close()
    }

    // bitmap is an empty picture of view at -SkuaShotScale pixels per point,
    // or at the window's own scale when none is given.
    @MainActor
    private static func bitmap(_ view: NSView) -> NSBitmapImageRep? {
        guard let scale else { return view.bitmapImageRepForCachingDisplay(in: view.bounds) }
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int((view.bounds.width * scale).rounded()),
            pixelsHigh: Int((view.bounds.height * scale).rounded()), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        rep?.size = view.bounds.size
        return rep
    }
}

// ShotWindow is the off-screen window a render draws in. It reports the
// -SkuaShotScale backing scale, so its layers draw at that many pixels per
// point on a display of any scale.
private final class ShotWindow: NSWindow {
    override var backingScaleFactor: CGFloat {
        let s = UserDefaults.standard.double(forKey: "SkuaShotScale")
        return s > 0 ? CGFloat(s) : super.backingScaleFactor
    }
}
#endif
