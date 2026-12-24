import XCTest

@testable import Skua

// WidgetPlacesTests checks how a widget's place choice is stored, resolved,
// and linked back into the app.
final class WidgetPlacesTests: XCTestCase {
    private let miami = SharedPlace(name: "Miami", lat: 25.76, lon: -80.19)
    private let dallas = SharedPlace(name: "Dallas", lat: 32.78, lon: -96.8)
    private let last = (lat: 30.27, lon: -97.74, name: "Austin")

    // testChoiceKeysRoundTrip checks a choice survives its stored key, and a
    // key that names no place means the phone's own location.
    func testChoiceKeysRoundTrip() {
        XCTAssertEqual(WidgetPlaceChoice.parse(WidgetPlaceChoice.saved(miami).id), .saved(miami))
        XCTAssertEqual(WidgetPlaceChoice.parse(WidgetPlaceChoice.here.id), .here)
        XCTAssertEqual(WidgetPlaceChoice.parse("junk"), .here)
        XCTAssertEqual(WidgetPlaceChoice.parse("Name|with|bars|1|2"), .here)
        let odd = SharedPlace(name: "Saint-Malo, Brittany", lat: 48.65, lon: -2.03)
        XCTAssertEqual(SharedPlace.parse(odd.id), odd)
    }

    // testSavedPlaceIsItself checks a saved choice ignores where the phone is.
    func testSavedPlaceIsItself() {
        let r = WidgetPlaces.resolve(.saved(miami), live: (32.78, -96.8), fix: dallas, last: last)
        XCTAssertEqual(r, ResolvedPlace(name: "Miami", lat: 25.76, lon: -80.19, here: false))
    }

    // testHereFollowsThePhone checks the phone's own location prefers the
    // system's live fix, named after the app's fix when near it, then the
    // app's fix, then the last place shown.
    func testHereFollowsThePhone() {
        let near = WidgetPlaces.resolve(.here, live: (32.79, -96.81), fix: dallas, last: last)
        XCTAssertEqual(near, ResolvedPlace(name: "Dallas", lat: 32.79, lon: -96.81, here: true))
        let far = WidgetPlaces.resolve(.here, live: (35.0, -90.0), fix: dallas, last: last)
        XCTAssertEqual(far, ResolvedPlace(name: "My location", lat: 35.0, lon: -90.0, here: true))
        let noFix = WidgetPlaces.resolve(.here, live: (35.0, -90.0), fix: nil, last: last)
        XCTAssertEqual(noFix?.name, "My location")
        let stale = WidgetPlaces.resolve(.here, live: nil, fix: dallas, last: last)
        XCTAssertEqual(stale, ResolvedPlace(name: "Dallas", lat: 32.78, lon: -96.8, here: true))
        let first = WidgetPlaces.resolve(.here, live: nil, fix: nil, last: last)
        XCTAssertEqual(first, ResolvedPlace(name: "Austin", lat: 30.27, lon: -97.74, here: true))
    }

    // testAppLinksRoundTrip checks the links widgets and controls open the
    // app with read back to what they name, and other links are refused.
    func testAppLinksRoundTrip() {
        for link in [AppLink.here, .radar, .forecast, .place(miami), .place(SharedPlace(name: "Café & Co", lat: -33.87, lon: 151.21))] {
            XCTAssertEqual(AppLink.parse(link.url), link, link.url.absoluteString)
        }
        XCTAssertNil(AppLink.parse(URL(string: "skua://watch/rain")!))
        XCTAssertNil(AppLink.parse(URL(string: "https://example.com/here")!))
        XCTAssertNil(AppLink.parse(URL(string: "skua://place?name=X")!))
    }
}
