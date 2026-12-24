import AppKit
import Combine
import CoreLocation
import SwiftUI

// MacController owns every store for the Mac app's lifetime, so the window and
// the menu bar show the same weather and loading carries on with the window
// closed.
@MainActor
final class MacController: ObservableObject {
    // shared is the one controller the scenes read.
    static let shared = MacController()

    // store holds the forecast, voice, and every feed.
    let store = WeatherStore()
    // location tracks the Mac's position.
    let location = LocationProvider()
    // alerts is the system's answer for notifications.
    let alerts = AlertsAccess()
    // layout is the card list, shared with the phone's layout settings.
    let layout = LayoutStore()
    // places is the saved place list.
    let places = PlacesStore(stored: !MacController.capturing)

    // capturing reports whether this launch is a debug capture, which never
    // reads the saved places.
    private static var capturing: Bool {
        #if DEBUG
        return SnapshotMode.isOn || SnapshotMode.windowShotOn || RainScan.isOn
        #else
        return false
        #endif
    }
    // plans is the list of planned outings.
    let plans = PlansStore()
    // calendar reads upcoming events for Bonxie and the flight plan.
    let calendar = CalendarStore()
    // style owns the theme.
    let style = StyleStore()
    // glances holds each sidebar place's own weather.
    let glances = PlaceGlances()
    // tenDay holds ten days of hours for the dashboard's grid.
    let tenDay = TenDayHours()
    // folds remembers which dashboard cards are folded on this Mac.
    let folds = CardFolds()

    // refreshInterval is how often the forecast reloads while the app runs.
    private let refreshInterval: Duration = .seconds(10 * 60)
    private var subscriptions = Set<AnyCancellable>()
    private var started = false
    // openMain opens the main window. A menu command sets it, since only a
    // scene can open one.
    var openMain: (() -> Void)?

    // init hands the weather store the events and plans to read event notes
    // for: the calendar's, or the fixed samples in a debug snapshot run.
    init() {
        store.outings = { [weak self] in
            guard let self else { return ([], []) }
            #if DEBUG
            if SnapshotMode.isOn { return (SnapshotMode.sampleEvents, plans.plans) }
            #endif
            return (calendar.events, plans.plans)
        }
    }

    // level is Bonxie's chosen voice.
    var level: String {
        VoiceChoice.resolve(UserDefaults.standard.string(forKey: VoiceChoice.key))
    }

    // start wires location and calendar updates and begins the refresh loop.
    // It asks the system's questions of nobody. Calling it again does nothing.
    func start() {
        guard !started else { return }
        started = true
        CloudSync.start()
        location.$fix
            .compactMap { $0 }
            .sink { [weak self] fix in
                guard let self else { return }
                store.useFix(fix)
                Task {
                    await self.store.nameFix(fix)
                    await self.load()
                }
            }
            .store(in: &subscriptions)
        calendar.$events
            .dropFirst()
            .sink { [weak self] _ in
                Task { await self?.reloadVoice() }
            }
            .store(in: &subscriptions)
        plans.$plans
            .dropFirst()
            .sink { [weak self] _ in
                Task { await self?.store.reloadEventNotes() }
            }
            .store(in: &subscriptions)
        places.$places
            .dropFirst()
            .sink { [weak self] _ in
                Task { await self?.refreshGlances() }
            }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: CloudSync.didChange)
            .sink { [weak self] _ in self?.cloudChanged() }
            .store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in Task { await self?.refreshIfStale() } }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in Task { await self?.refreshIfStale() } }
            .store(in: &subscriptions)
        // The main window raises both alerts, so a menu command that meets one
        // opens it.
        location.$offShown.merge(with: location.$lostShown)
            .filter { $0 }
            .sink { [weak self] _ in self?.openMain?() }
            .store(in: &subscriptions)
        calendar.refresh()
        location.start(hasPlace: store.coordinate != nil)
        Task { await alerts.refresh() }
        Task { await load() }
        Task { await refreshLoop() }
    }

    // cloudChanged re-reads settings another device changed and redraws
    // Bonxie's line in case the voice changed.
    private func cloudChanged() {
        places.reload()
        plans.reload()
        layout.reload()
        style.refresh()
        Task { await reloadVoice() }
    }

    // load fetches everything for the current place.
    func load() async {
        await store.load(level: level, next: calendar.nextEvent)
        await loadTenDay()
        await refreshGlances()
    }

    // loadTenDay fetches the grid's hours for the current place, if any.
    private func loadTenDay() async {
        guard let at = store.coordinate else { return }
        await tenDay.load(at, fallback: store.forecast?.hourly ?? [])
    }

    // refreshGlances files the shown forecast under its sidebar row, then
    // fetches any other place whose glance is missing or stale.
    func refreshGlances() async {
        if let fc = store.forecast, let key = shownKey {
            glances.take(fc, for: key)
        }
        await glances.refresh(places.places, here: location.fix)
    }

    // shownKey is the glance key of the place on screen, nil for a searched
    // place that is not saved.
    private var shownKey: String? {
        if store.isDeviceFix { return PlaceGlances.hereKey }
        return places.places.first { store.isShowing($0) }?.id
    }

    // reloadVoice redraws Bonxie's line without refetching the forecast.
    func reloadVoice() async {
        await store.reloadVoice(level: level, next: calendar.nextEvent)
    }

    // show switches to a saved place and loads it.
    func show(_ place: SavedPlace) {
        pick(CLLocationCoordinate2D(latitude: place.lat, longitude: place.lon), name: place.name)
    }

    // pick switches to a searched coordinate and loads it.
    func pick(_ coord: CLLocationCoordinate2D, name: String) {
        location.placeChosen()
        store.use(coord, name: name)
        Task { await load() }
    }

    // step moves through the sidebar's places, My Location first, by offset,
    // wrapping at either end.
    func step(by offset: Int) {
        let list = places.places
        let count = list.count + 1
        let at = store.isDeviceFix ? 0 : (list.firstIndex { store.isShowing($0) }.map { $0 + 1 } ?? 0)
        let next = ((at + offset) % count + count) % count
        if next == 0 {
            showMyLocation()
        } else {
            show(list[next - 1])
        }
    }

    // showMyLocation asks for a fresh fix, which loads when it arrives. With
    // location off or no fix found, the main window says so.
    func showMyLocation() {
        location.request(hasPlace: store.coordinate != nil)
    }

    // refreshIfStale reloads whatever has aged past its limit: the forecast
    // after ten minutes, the ten-day hours after thirty, each place's glance
    // after twenty. It runs on a timer, on wake, and when the app comes forward.
    // The calendar is read first, so Bonxie's line has the right next event.
    func refreshIfStale() async {
        calendar.refresh()
        await alerts.refresh()
        await store.reloadIfStale(level: level, next: calendar.nextEvent)
        await loadTenDay()
        await refreshGlances()
    }

    // refreshLoop reloads stale data and checks for severe alerts on a timer.
    private func refreshLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: refreshInterval)
            style.refresh()
            await refreshIfStale()
            await Notifier.backgroundCheck()
        }
    }
}
