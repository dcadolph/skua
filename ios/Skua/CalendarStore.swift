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

// CalendarStore reads the device calendar with permission and exposes the next
// stretch of timed events, so the flight plan can put weather on your actual day.
@MainActor
final class CalendarStore: ObservableObject {
    // events is the upcoming timed events, soonest first.
    @Published var events: [CalEvent] = []
    // authorized reports whether calendar access was granted.
    @Published var authorized = false

    // nextEvent is the soonest event starting within the next eighteen hours, for
    // the bird to weather-check. Nil when nothing is coming up that soon.
    var nextEvent: CalEvent? {
        let now = Date()
        let horizon = now.addingTimeInterval(18 * 3600)
        return events.first { $0.start > now && $0.start < horizon }
    }

    private let store = EKEventStore()

    init() {
        #if DEBUG
        if let sample = ShotFixture.events() { events = sample }
        #endif
    }

    // request asks for calendar access once and loads events on grant. It is safe
    // to call every launch; the system only prompts the first time.
    func request() {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            Task { @MainActor in
                self?.authorized = granted
                if granted { self?.load() }
            }
        }
    }

    // load pulls the next ten days of timed events across all calendars,
    // events already under way included. Each reader picks its own window.
    func load() {
        let now = Date()
        let predicate = store.predicateForEvents(
            withStart: now, end: now.addingTimeInterval(10 * 86400), calendars: nil)
        let found: [CalEvent] = store.events(matching: predicate)
            .filter { !$0.isAllDay }
            .compactMap { ev in
                guard let start = ev.startDate, let end = ev.endDate, let title = ev.title, !title.isEmpty
                else { return nil }
                let id = ev.eventIdentifier ?? "\(Int(start.timeIntervalSince1970))-\(title)"
                return CalEvent(id: id, title: title, start: start, end: end, location: ev.location)
            }
            .sorted { $0.start < $1.start }
        events = Array(found.prefix(80))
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
