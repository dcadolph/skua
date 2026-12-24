import CoreLocation
import Foundation

// PositionSource is where the device's position comes from, so tests can stand
// in for the system.
@MainActor
protocol PositionSource: AnyObject {
    // permission is the system's answer for location.
    var permission: Permission { get }
    // recent is a position the system already holds from the last half hour,
    // nil when it has none.
    var recent: CLLocationCoordinate2D? { get }
    // onPermission is called when the answer may have changed.
    var onPermission: (() -> Void)? { get set }
    // onPosition is called with each position, nil when a request failed.
    var onPosition: ((CLLocationCoordinate2D?) -> Void)? { get set }
    // ask raises the system's question, which shows only the first time.
    func ask()
    // locate requests one position.
    func locate()
}

// DevicePosition is the system's own location service.
@MainActor
final class DevicePosition: NSObject, PositionSource, CLLocationManagerDelegate {
    var onPermission: (() -> Void)?
    var onPosition: ((CLLocationCoordinate2D?) -> Void)?
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var permission: Permission { Permission(manager.authorizationStatus) }

    var recent: CLLocationCoordinate2D? {
        guard let known = manager.location, -known.timestamp.timeIntervalSinceNow < 30 * 60 else { return nil }
        return known.coordinate
    }

    func ask() { manager.requestWhenInUseAuthorization() }

    func locate() { manager.requestLocation() }

    // locationManagerDidChangeAuthorization passes on a new answer.
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in onPermission?() }
    }

    // locationManager did update passes on the first position.
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let at = locations.first?.coordinate else { return }
        Task { @MainActor in onPosition?(at) }
    }

    // locationManager failure passes on that no position came.
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in onPosition?(nil) }
    }
}

// LocationProvider finds the device's position when the person wants it and
// republishes it. Only request, which a tap calls, raises the system's
// question.
@MainActor
final class LocationProvider: ObservableObject {
    // fix is the resolved device coordinate, nil until located.
    @Published private(set) var fix: CLLocationCoordinate2D?
    // permission is the system's answer for location.
    @Published private(set) var permission: Permission
    // finding is how the search for a position is going.
    @Published private(set) var finding = Finding.idle
    // offShown raises the alert that says location is off.
    @Published var offShown = false

    // source is where positions come from.
    private let source: PositionSource
    // patience is how long to look before saying Skua cannot find the person.
    private let patience: Duration
    // wanted reports whether a position that arrives should be shown. Choosing
    // a place clears it, so a late position never moves the person off it.
    private var wanted = false
    // waiting ends the search when patience runs out.
    private var waiting: Task<Void, Never>?

    // init reads the answer the system already has and asks nothing. A debug
    // capture reads as allowed and never looks.
    init(source: PositionSource? = nil, patience: Duration = .seconds(15)) {
        let source = source ?? DevicePosition()
        self.source = source
        self.patience = patience
        permission = CaptureRun.isOn ? .allowed : source.permission
        guard !CaptureRun.isOn else { return }
        source.onPermission = { [weak self] in self?.answered() }
        source.onPosition = { [weak self] in self?.arrived($0) }
    }

    // isLooking reports a search under way.
    var isLooking: Bool { permission == .allowed && finding == .looking }

    // start begins a launch: it finds the device when that is already allowed,
    // and otherwise only remembers whether a position would be welcome, which
    // it is while there is no place.
    func start(hasPlace: Bool) {
        wanted = !hasPlace || permission == .allowed
        if permission == .allowed { locate() }
    }

    // request is the person asking for their own location. It raises the
    // system's question the first time, and says so when location is off.
    func request() {
        switch permission {
        case .notAsked:
            wanted = true
            source.ask()
        case .allowed:
            wanted = true
            locate()
        case .refused:
            offShown = true
        }
    }

    // requestQuietly finds the device only when that is already allowed, for a
    // link from a widget, where nobody asked to be asked.
    func requestQuietly() {
        guard permission == .allowed else { return }
        wanted = true
        locate()
    }

    // placeChosen ends the search, since the person picked a place instead.
    func placeChosen() {
        wanted = false
        waiting?.cancel()
        finding = .idle
    }

    // answered takes the system's new answer, and looks at once when a
    // position is wanted.
    private func answered() {
        let now = source.permission
        guard now != permission else { return }
        permission = now
        if now == .allowed {
            if wanted { locate() }
        } else {
            waiting?.cancel()
            finding = .idle
        }
    }

    // locate requests a position. One the system already holds is published at
    // once, since a fresh one on a Mac can take minutes.
    private func locate() {
        finding = .looking
        waiting?.cancel()
        waiting = Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            guard !Task.isCancelled else { return }
            self?.finding = .lost
        }
        if let known = source.recent { arrived(known) }
        source.locate()
    }

    // arrived publishes a wanted position, however late. A nil ends a search
    // that has found nothing.
    private func arrived(_ at: CLLocationCoordinate2D?) {
        guard wanted else { return }
        guard let at else {
            if finding == .looking {
                waiting?.cancel()
                finding = .lost
            }
            return
        }
        waiting?.cancel()
        finding = .idle
        fix = at
    }
}
