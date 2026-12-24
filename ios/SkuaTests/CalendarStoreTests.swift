import Combine
import EventKit
import XCTest

@testable import Skua

// FakeCalendar is a calendar the tests can change.
@MainActor
private final class FakeCalendar: CalendarSource {
    var permission = Permission.allowed
    // all is every event the calendar holds.
    var all: [CalEvent] = []
    // reads counts the times the events were read.
    private(set) var reads = 0
    // asks counts the times access was asked for.
    private(set) var asks = 0

    func askAccess() async { asks += 1 }

    func events(from start: Date, to end: Date) -> [CalEvent] {
        reads += 1
        return all.filter { $0.end > start && $0.start < end }
    }
}

// CalendarStoreTests checks the events follow the calendar while Skua runs.
@MainActor
final class CalendarStoreTests: XCTestCase {
    // clock is the time the store under test sees.
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private let calendar = FakeCalendar()

    // store is a store on the fake calendar that waits a tenth of a second
    // after a change.
    private func store() -> CalendarStore {
        CalendarStore(source: calendar, settle: .milliseconds(100), now: { [unowned self] in clock })
    }

    // event is an hour-long event starting some hours from the clock.
    private func event(_ id: String, in hours: Double) -> CalEvent {
        let start = clock.addingTimeInterval(hours * 3600)
        return CalEvent(id: id, title: id, start: start, end: start.addingTimeInterval(3600), location: nil)
    }

    // changed posts the system's change notice some number of times and waits
    // for the read it causes, up to ten seconds, since a busy simulator can
    // hold the main thread.
    private func changed(times: Int = 1) async {
        let before = calendar.reads
        for _ in 0..<times { NotificationCenter.default.post(name: .EKEventStoreChanged, object: nil) }
        for _ in 0..<200 where calendar.reads == before {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    // testChangesShow checks an added, a moved, and a deleted event each reach
    // the store after a change notice.
    func testChangesShow() async {
        calendar.all = [event("run", in: 2)]
        let s = store()
        s.refresh()
        calendar.all.append(event("lunch", in: 4))
        await changed()
        XCTAssertEqual(s.events.map(\.id), ["run", "lunch"])
        calendar.all[0] = event("run", in: 6)
        await changed()
        XCTAssertEqual(s.events, [event("lunch", in: 4), event("run", in: 6)])
        calendar.all.removeFirst()
        await changed()
        XCTAssertEqual(s.events.map(\.id), ["lunch"])
    }

    // testNoticesTogetherReadOnce checks a burst of notices causes one read.
    func testNoticesTogetherReadOnce() async {
        let s = store()
        s.refresh()
        let before = calendar.reads
        await changed(times: 5)
        // Three more quiet periods give any second read time to show.
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(calendar.reads, before + 1)
        withExtendedLifetime(s) {}
    }

    // testUnchangedPublishesNothing checks reading the same events again does
    // not announce a change.
    func testUnchangedPublishesNothing() {
        calendar.all = [event("run", in: 2)]
        let s = store()
        s.refresh()
        var said = 0
        let watch = s.objectWillChange.sink { said += 1 }
        s.refresh()
        XCTAssertEqual(said, 0)
        watch.cancel()
    }

    // testAccessRemovedEmpties checks losing access clears the events and never
    // raises the system's question.
    func testAccessRemovedEmpties() {
        calendar.all = [event("run", in: 2)]
        let s = store()
        s.refresh()
        XCTAssertEqual(s.permission, .allowed)
        calendar.permission = .refused
        s.refresh()
        XCTAssertEqual(s.events, [])
        XCTAssertEqual(s.permission, .refused)
        XCTAssertEqual(calendar.asks, 0)
    }

    // testWindowMoves checks a store left running reads the days ahead of now,
    // not of its launch.
    func testWindowMoves() {
        calendar.all = [event("run", in: 2), event("trip", in: 15 * 24)]
        let s = store()
        s.refresh()
        XCTAssertEqual(s.events.map(\.id), ["run"])
        clock = clock.addingTimeInterval(11 * 86400)
        s.refresh()
        XCTAssertEqual(s.events.map(\.id), ["trip"])
    }
}
