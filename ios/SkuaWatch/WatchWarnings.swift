import Foundation

// WatchWarnings keeps the official warnings for the place the watch shows. It
// asks for them beside each forecast, holds the last good answer through a
// failed check, and takes each warning down when it ends.
@MainActor
final class WatchWarnings: ObservableObject {
    // Ask fetches the warnings at a point.
    typealias Ask = @Sendable (_ lat: Double, _ lon: Double) async throws -> [WeatherAlert]

    // Spot is a place whose warnings are watched before its forecast lands.
    struct Spot: Equatable {
        // lat is the latitude.
        let lat: Double
        // lon is the longitude.
        let lon: Double
        // name is a named place's name, nil for where the person is.
        var name: String?
        // zone is the place's time zone, nil while it is not known.
        var zone: TimeZone?

        // words say which place it is, like "For Eugene".
        var words: String { name.map { "For \($0)" } ?? "Where you are now" }
    }

    // Kept is the last check, stored beside the forecast.
    struct Kept: Codable {
        // lat is the latitude the warnings are for.
        let lat: Double
        // lon is the longitude the warnings are for.
        let lon: Double
        // alerts are the last good answer's warnings, most severe first.
        var alerts: [WeatherAlert]
        // gotAt is when the last good answer came, nil before the first.
        var gotAt: Date?
        // askedAt is when the service was last asked.
        var askedAt: Date
        // failed reports whether that last ask failed.
        var failed: Bool

        // covers reports whether the warnings hold for a point, about two
        // kilometers around the one they were fetched for.
        func covers(_ lat: Double, _ lon: Double) -> Bool {
            WatchWarnings.near((self.lat, self.lon), (lat, lon))
        }
    }

    // shared is the app's one set of warnings.
    static let shared = WatchWarnings(file: storedURL)

    // gap is the least time between asks for a place that nobody asked for by hand.
    static let gap: TimeInterval = 5 * 60

    // standing are the warnings that hold now for the place shown, most severe first.
    @Published private(set) var standing: [WeatherAlert] = []
    // unchecked reports that the last check for the place shown failed.
    @Published private(set) var unchecked = false
    // elsewhere is the place the warnings are for when the forecast on screen is
    // for another one, nil otherwise.
    @Published private(set) var elsewhere: Spot?
    // clock is the clock the warnings' times are told on.
    @Published private(set) var clock = WarningClock.shownPlace
    // asking is the ask on its way, which a background wake waits on.
    private(set) var asking: Task<Void, Never>?

    // file is where the last check is stored, nil to keep it in memory only.
    private let file: URL?
    // ask fetches the warnings.
    private let ask: Ask
    // kept is the last check, nil before the first.
    private var kept: Kept?
    // page is the point the forecast on screen is for, nil with none.
    private var page: (lat: Double, lon: Double)?
    // followed is the place moved to, until its forecast lands.
    private var followed: Spot?
    // shown is the point whose warnings are on screen.
    private var shown: (lat: Double, lon: Double)? { followed.map { ($0.lat, $0.lon) } ?? page }
    // askingFor is the point of the ask on its way.
    private var askingFor: Kept?
    // expiry waits for the next warning to end.
    private var expiry: Task<Void, Never>?

    // init reads the last check from file and asks with ask.
    init(file: URL?, ask: @escaping Ask = { try await NationalWeatherService.warnings(lat: $0, lon: $1) }) {
        self.file = file
        self.ask = ask
        kept = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }
    }

    // storedURL is the stored check inside the App Group container.
    private static var storedURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedStore.suiteName)?
            .appendingPathComponent("watch-warnings.json")
    }

    // show follows the forecast on screen to its place.
    func show(lat: Double, lon: Double) {
        page = (lat, lon)
        followed = nil
        place()
    }

    // follow turns to a place whose forecast is still to come, so its warnings
    // never wait for the weather.
    func follow(_ spot: Spot) {
        followed = spot
        place()
    }

    // learn sets the time zone of the place being followed once it is known.
    func learn(_ zone: TimeZone, for spot: Spot) {
        guard followed == spot else { return }
        followed?.zone = zone
        place()
    }

    // place works out what to say about where the warnings are for.
    private func place() {
        let away = followed.map { f in page.map { !Self.near($0, (f.lat, f.lon)) } ?? true } ?? false
        clock = away ? followed?.zone.map { WarningClock(zone: $0) } ?? .unsure : .shownPlace
        elsewhere = away && page != nil ? followed : nil
        refreshStanding()
    }

    // near reports whether the warnings at one point hold at another, about two
    // kilometers around it.
    nonisolated private static func near(_ a: (lat: Double, lon: Double), _ b: (lat: Double, lon: Double)) -> Bool {
        abs(a.lat - b.lat) < 0.02 && abs(a.lon - b.lon) < 0.02
    }

    // check asks for a place's warnings without holding up the caller. It asks
    // at most once every five minutes for a place, unless byHand is set, and
    // an ask already on its way for the place serves for both.
    func check(lat: Double, lon: Double, byHand: Bool = false, now: Date = Date()) {
        if let askingFor {
            if askingFor.covers(lat, lon) { return }
            asking?.cancel()
        } else if !Self.mayAsk(kept, lat: lat, lon: lon, byHand: byHand, now: now) {
            return
        }
        let blank = Kept(lat: lat, lon: lon, alerts: [], gotAt: nil, askedAt: now, failed: true)
        askingFor = blank
        asking = Task { [ask] in
            let got = try? await ask(lat, lon)
            guard !Task.isCancelled else { return }
            self.take(got, for: blank)
        }
        refreshStanding()
    }

    // held returns the warnings that stand now for a point, whatever is on screen.
    func held(lat: Double, lon: Double, now: Date = Date()) -> [WeatherAlert] {
        guard let kept, kept.covers(lat, lon) else { return [] }
        return kept.alerts.filter { $0.stands(at: now) }
    }

    // mayAsk reports whether a place is due an ask: always by hand or for a
    // new place, and otherwise once the gap since the last one has passed. A
    // last ask in the future means the clock moved, so it does not count.
    static func mayAsk(_ kept: Kept?, lat: Double, lon: Double, byHand: Bool, now: Date) -> Bool {
        guard !byHand, let kept, kept.covers(lat, lon) else { return true }
        return !(0..<gap).contains(now.timeIntervalSince(kept.askedAt))
    }

    // take applies an answer, nil when the check failed. A failed check keeps
    // the warnings already held for the place, since no answer is not an all clear.
    private func take(_ alerts: [WeatherAlert]?, for asked: Kept) {
        askingFor = nil
        var next = asked
        if let alerts {
            (next.alerts, next.gotAt, next.failed) = (alerts, Date(), false)
        } else if let kept, kept.covers(asked.lat, asked.lon) {
            next = kept
            (next.askedAt, next.failed) = (asked.askedAt, true)
        }
        kept = next
        if let file, let data = try? JSONEncoder().encode(next) { try? data.write(to: file, options: .atomic) }
        refreshStanding()
    }

    #if DEBUG
    // replay puts a capture's warnings on screen in place of a check.
    func replay(_ alerts: [WeatherAlert], failed: Bool, lat: Double, lon: Double) {
        kept = Kept(lat: lat, lon: lon, alerts: alerts, gotAt: Date(), askedAt: Date(), failed: failed)
        refreshStanding()
    }
    #endif

    // refreshStanding works out what the place shown has standing, and waits
    // for the next warning to end. A place that no check covers says so once
    // nothing is on its way for it.
    func refreshStanding(now: Date = Date()) {
        expiry?.cancel()
        expiry = nil
        guard let shown, let kept else { return }
        guard kept.covers(shown.lat, shown.lon) else {
            standing = []
            unchecked = askingFor == nil
            return
        }
        standing = kept.alerts.filter { $0.stands(at: now) }
        unchecked = kept.failed
        guard let next = standing.compactMap(\.end).min() else { return }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.refreshStanding()
        }
    }
}
