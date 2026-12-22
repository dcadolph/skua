import CoreLocation
import MapKit
import XCTest

@testable import Skua

// PlaceSwitchTests covers what must stay with a place when another is shown:
// its weather, its alerts, and the radar tiles drawn over it.
@MainActor
final class PlaceSwitchTests: XCTestCase {
    private let monterey = CLLocationCoordinate2D(latitude: 36.60, longitude: -121.89)
    private let miami = CLLocationCoordinate2D(latitude: 25.76, longitude: -80.19)

    // testSwitchClearsTheOldWeather checks one place's weather never shows under
    // another's name, and that a fix settling nearby keeps what is there.
    func testSwitchClearsTheOldWeather() {
        let store = WeatherStore()
        store.use(monterey, name: "Monterey")
        store.voice = Voice(line: "Fog.", briefing: "", art: "fog")
        store.correction = "Later"
        store.failed = true
        store.use(CLLocationCoordinate2D(latitude: 36.61, longitude: -121.90), name: "My location", deviceFix: true)
        XCTAssertEqual(store.voice?.line, "Fog.")
        store.use(miami, name: "Miami")
        XCTAssertNil(store.voice)
        XCTAssertNil(store.correction)
        XCTAssertNil(store.fetchedAt)
        XCTAssertFalse(store.failed)
    }

    // testAlertsStayWithThePhone checks looking up another city leaves alerts on
    // the phone's own location, and that with none known they follow the screen.
    func testAlertsStayWithThePhone() {
        let home = SharedPlace(name: "Monterey", lat: 36.60, lon: -121.89)
        let browsing = WidgetPlaces.watched(fix: home, last: (25.76, -80.19, "Miami", false))
        XCTAssertEqual(browsing, ResolvedPlace(name: "Monterey", lat: 36.60, lon: -121.89, here: true))
        let moved = WidgetPlaces.watched(fix: home, last: (30.27, -97.74, "Austin", true))
        XCTAssertEqual(moved, ResolvedPlace(name: "Austin", lat: 30.27, lon: -97.74, here: true))
        let unknown = WidgetPlaces.watched(fix: nil, last: (25.76, -80.19, "Miami", false))
        XCTAssertEqual(unknown, ResolvedPlace(name: "Miami", lat: 25.76, lon: -80.19, here: false))
    }

    // testRadarTilesPastTheDeepest checks a closer tile is cut from the right
    // corner of the closest one the service has.
    func testRadarTilesPastTheDeepest() {
        let same = RadarTiles.source(of: MKTileOverlayPath(x: 20, y: 44, z: 7, contentScaleFactor: 2))
        XCTAssertEqual(same.path.z, 7)
        XCTAssertEqual(same.part, CGRect(x: 0, y: 0, width: 1, height: 1))
        let near = RadarTiles.source(of: MKTileOverlayPath(x: 83, y: 178, z: 9, contentScaleFactor: 2))
        XCTAssertEqual([near.path.x, near.path.y, near.path.z], [20, 44, 7])
        XCTAssertEqual(near.part, CGRect(x: 0.75, y: 0.5, width: 0.25, height: 0.25))
    }

    // testRadarCutKeepsTheRightCorner checks the cut comes from the top left when
    // asked, at the whole tile's size.
    func testRadarCutKeepsTheRightCorner() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let tile = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format).pngData { ctx in
            UIColor.blue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        }
        for (part, red) in [(CGRect(x: 0, y: 0, width: 0.5, height: 0.5), true), (CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5), false)] {
            let cut = try XCTUnwrap(RadarTiles.cut(tile, part: part).flatMap(UIImage.init(data:))?.cgImage)
            XCTAssertEqual(cut.width, 64)
            var px = [UInt8](repeating: 0, count: 4)
            let ctx = CGContext(
                data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(cut, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            XCTAssertEqual(px[0] > px[2], red)
        }
    }

    // testAlertsNameTheirPlace checks the first line says where, found or not.
    func testAlertsNameTheirPlace() {
        XCTAssertEqual(alertTitle("Flood Warning", place: "Monterey"), "Monterey: Flood Warning")
        XCTAssertEqual(alertTitle("Rain soon", place: "My location"), "Your location: Rain soon")
    }

    // testSpokenUnits checks VoiceOver hears the unit in words.
    func testSpokenUnits() {
        XCTAssertEqual(spokenUnits("Wind 12 km/h"), "Wind 12 kilometers per hour")
        XCTAssertEqual(spokenUnits("Wind 12 mph"), "Wind 12 mph")
    }

    // testMetricReadings checks each reading carries the unit it is in.
    func testMetricReadings() {
        XCTAssertEqual(pressureText(1013.2, imperial: false), "1013 hPa")
        XCTAssertEqual(pressureText(1013.2, imperial: true), "29.92 inHg")
        XCTAssertEqual(distanceText(16, imperial: false), "16.0 km")
        XCTAssertEqual(distanceText(16, imperial: true), "9.9 mi")
        XCTAssertEqual(rainText(12.7, imperial: false), "12.7 mm")
        XCTAssertEqual(rainText(12.7, imperial: true), "0.50 in")
    }
}
