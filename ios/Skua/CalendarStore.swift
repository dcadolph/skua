import Combine
import EventKit
import Foundation

// CalEvent is a calendar event distilled to what the flight plan needs: a titled,
// timed block it can grade against the weather.
struct CalEvent: Identifiable, Equatable {
    // id is the event's stable identifier.
    let id: String
    // title is the event's name.
    let title: String
    // start is when it begins.
    let start: Date
    // end is when it ends.
    let end: Date
    // location is the event's place text, when set.
    let location: String?
}

// CalendarSource is the calendar the store reads, so tests can stand in for
// the device's own.
@MainActor
protocol CalendarSource: AnyObject {
    // canRead reports whether the person has given full calendar access.
    var canRead: Bool { get }
    // askAccess raises the system's question the first time, and answers
    // whether access is given.
    func askAccess() async -> Bool
    // events lists the timed events between two moments, across all calendars.
    func events(from start: Date, to end: Date) -> [CalEvent]
}

// DeviceCalendar is the device's own calendar.
@MainActor
final class DeviceCalendar: CalendarSource {
    private let store = EKEventStore()

    var canRead: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func askAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    func events(from start: Date, to end: Date) -> [CalEvent] {
        store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .filter { !$0.isAllDay }
            .compactMap { ev in
                guard let start = ev.startDate, let end = ev.endDate, let title = ev.title, !title.isEmpty
                else { return nil }
                let id = ev.eventIdentifier ?? "\(Int(start.timeIntervalSince1970))-\(title)"
                return CalEvent(id: id, title: title, start: start, end: end, location: ev.location)
            }
    }
}

// CalendarStore reads the device calendar with permission and exposes the next
// stretch of timed events, so the flight plan can put weather on your actual day.
@MainActor
final class CalendarStore: ObservableObject {
    // events is the upcoming timed events, soonest first.
    @Published private(set) var events: [CalEvent] = []
    // authorized reports whether calendar access was granted.
    @Published private(set) var authorized = false

    // nextEvent is the soonest event starting within the next eighteen hours, for
    // the bird to weather-check. Nil when nothing is coming up that soon.
    var nextEvent: CalEvent? {
        let now = now()
        let horizon = now.addingTimeInterval(18 * 3600)
        return events.first { $0.start > now && $0.start < horizon }
    }

    // source is the calendar read.
    private let source: CalendarSource
    // settle is how long the calendar must stay quiet after a change before it
    // is read, since a sync sends several notices together.
    private let settle: Duration
    // now tells the time.
    private let now: () -> Date
    // fixed keeps a debug capture's sample events in place of the calendar.
    private var fixed = false
    // changes listens for the system's calendar change notice.
    private var changes: AnyCancellable?
    // pending is the read waiting for the calendar to go quiet, nil when none is.
    private var pending: Task<Void, Never>?

    // init starts empty and listens for calendar changes. Nothing is read until
    // refresh, request, or a change.
    init(source: CalendarSource? = nil, settle: Duration = .seconds(1), now: @escaping () -> Date = Date.init) {
        self.source = source ?? DeviceCalendar()
        self.settle = settle
        self.now = now
        #if DEBUG
        if let sample = ShotFixture.events() {
            events = sample
            fixed = true
        }
        #endif
        changes = NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.changed() }
            }
    }

    // changed reads the events once the calendar has been quiet for a moment.
    private func changed() {
        pending?.cancel()
        pending = Task { [weak self, settle] in
            try? await Task.sleep(for: settle)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    // request asks for calendar access once and loads events on grant. It is safe
    // to call every launch; the system only prompts the first time.
    func request() {
        Task {
            _ = await source.askAccess()
            refresh()
        }
    }

    // refresh reads the next ten days of timed events, events already under way
    // included. Each reader picks its own window. Without access the list is
    // empty, and the system's question is never raised from here. The same
    // events as before announce nothing, so an unchanged calendar redraws nothing.
    func refresh() {
        guard !fixed else { return }
        let allowed = source.canRead
        if authorized != allowed { authorized = allowed }
        let from = now()
        let found = allowed
            ? Array(source.events(from: from, to: from.addingTimeInterval(10 * 86400))
                .sorted { $0.start < $1.start }.prefix(80))
            : []
        if events != found { events = found }
    }
}

#if DEBUG
extension ShotFixture {
    // ShotEvent is one sample event in a fixture's events.json: its title, the
    // day counted from today, and its start and end hours on that day.
    private struct ShotEvent: Decodable {
        // title is the event's name.
        let title: String
        // day is the day counted from today, 0 for today.
        let day: Double
        // start is the hour the event starts, e.g. 16.5 for 4:30 PM.
        let start: Double
        // end is the hour the event ends.
        let end: Double
    }

    // events is the fixture's sample calendar, placed on today's date, nil
    // outside a fixture capture or when the fixture has none.
    static func events() -> [CalEvent]? {
        guard let url = file("events"), let data = try? Data(contentsOf: url),
            let list = try? JSONDecoder().decode([ShotEvent].self, from: data)
        else { return nil }
        let day = Calendar.current.startOfDay(for: Date())
        return list.enumerated().map { i, e in
            CalEvent(
                id: "f\(i)", title: e.title,
                start: day.addingTimeInterval(e.day * 86400 + e.start * 3600),
                end: day.addingTimeInterval(e.day * 86400 + e.end * 3600), location: nil)
        }
    }
}
#endif
