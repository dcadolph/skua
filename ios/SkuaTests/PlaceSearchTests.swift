import XCTest

@testable import Skua

// PlaceSearchTests covers place search replies that arrive out of order or not at all.
@MainActor
final class PlaceSearchTests: XCTestCase {
    // place builds one search result.
    private func place(_ id: Int, _ name: String) -> GeoResult {
        GeoResult(id: id, name: name, latitude: 44, longitude: -123, admin1: nil, country: nil)
    }

    // The reply for "Eu" arrives after the one for "Eugene", and the "Eugene"
    // results stay.
    func testLateReplyKeepsNewerResults() async {
        var shown: [GeoResult] = []
        var late: CheckedContinuation<[GeoResult], Never>?
        let asked = expectation(description: "the first query is sent")

        let first = Task {
            let found = await freshPlaces("Eu", pause: .zero) { _ in
                await withCheckedContinuation { reply in
                    late = reply
                    asked.fulfill()
                }
            }
            if let found { shown = found }
        }
        await fulfillment(of: [asked], timeout: 5)

        first.cancel()
        let eugene = place(2, "Eugene")
        if let found = await freshPlaces("Eugene", pause: .zero, search: { _ in [eugene] }) {
            shown = found
        }
        XCTAssertEqual(shown.map(\.name), ["Eugene"])

        late?.resume(returning: [place(1, "Eu")])
        await first.value
        XCTAssertEqual(shown.map(\.name), ["Eugene"])
    }

    // A lookup that gets no answer is asked again, and gives up after three.
    func testNoAnswerAsksAgain() async {
        let eugene = place(2, "Eugene")
        var asked = 0
        let found = await freshPlaces("Eugene", pause: .zero, again: .zero) { _ in
            asked += 1
            return asked < 3 ? nil : [eugene]
        }
        XCTAssertEqual(found?.map(\.name), ["Eugene"])
        XCTAssertEqual(asked, 3)

        asked = 0
        let none = await freshPlaces("Eugene", pause: .zero, again: .zero) { _ in
            asked += 1
            return nil
        }
        XCTAssertEqual(none?.count, 0)
        XCTAssertEqual(asked, 3)
    }

    // A name nobody knows is an answer, so it is asked once.
    func testUnknownNameAsksOnce() async {
        var asked = 0
        let found = await freshPlaces("Zzyzzx", pause: .zero, again: .zero) { _ in
            asked += 1
            return []
        }
        XCTAssertEqual(found?.count, 0)
        XCTAssertEqual(asked, 1)
    }

    // A query too short to search clears the list without asking.
    func testShortQueryClears() async {
        let found = await freshPlaces(" E ", pause: .zero) { _ in
            XCTFail("a one letter query was sent")
            return []
        }
        XCTAssertEqual(found?.count, 0)
    }
}
