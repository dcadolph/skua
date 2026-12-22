import AppKit
import MapKit

// RadarStill draws one radar frame over a muted dark map as a plain image, so
// the dashboard card shows the rain without keeping a live map engine running.
enum RadarStill {
    // span is the map's height in degrees, the same view the live map opens on.
    static let span = 5.5

    // render returns the map around center at size in points, the radar frame at
    // path laid over it, and a dot on the place. It returns nil on failure.
    static func render(host: String, path: String, center: CLLocationCoordinate2D, size: CGSize) async -> NSImage? {
        guard size.width > 20, size.height > 20 else { return nil }
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(
            center: center, span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span))
        options.size = size
        options.appearance = NSAppearance(named: .darkAqua)
        options.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        options.pointOfInterestFilter = .excludingAll
        guard let snap = try? await MKMapSnapshotter(options: options).start() else { return nil }

        // The snapshot is Web Mercator, so longitude maps linearly to x and
        // Mercator y to y. Two reference points give both scales.
        let origin = snap.point(for: center)
        let step = snap.point(for: CLLocationCoordinate2D(
            latitude: center.latitude + 1, longitude: center.longitude + 1))
        let ptPerLon = step.x - origin.x
        let ptPerMerc = (step.y - origin.y) / (merc(center.latitude + 1) - merc(center.latitude))
        guard ptPerLon > 0, ptPerMerc > 0 else { return nil }
        let west = center.longitude - origin.x / ptPerLon
        let east = center.longitude + (size.width - origin.x) / ptPerLon
        let south = lat(merc(center.latitude) - origin.y / ptPerMerc)
        let north = lat(merc(center.latitude) + (size.height - origin.y) / ptPerMerc)

        // Pick the zoom whose tiles are closest to the screen's pixels without
        // fetching more than needed: radar is soft, so a slight upscale is fine.
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let z = max(1, min(7, Int(log2(ptPerLon * scale * 360 / 512))))
        let n = Double(1 << z)
        let x0 = Int(floor((west + 180) / 360 * n)), x1 = Int(floor((east + 180) / 360 * n))
        let y0 = tileY(north, n), y1 = tileY(south, n)
        guard x1 - x0 < 12, y1 - y0 < 12 else { return nil }

        var tiles: [(rect: CGRect, image: NSImage)] = []
        await withTaskGroup(of: (CGRect, NSImage)?.self) { group in
            for x in x0...x1 {
                for y in y0...y1 where y >= 0 && y < Int(n) {
                    let wrapped = ((x % Int(n)) + Int(n)) % Int(n)
                    guard let url = URL(string: "\(host)\(path)/512/\(z)/\(wrapped)/\(y)/2/1_1.png") else { continue }
                    let left = (Double(x) / n * 360 - 180 - center.longitude) * ptPerLon + origin.x
                    let right = (Double(x + 1) / n * 360 - 180 - center.longitude) * ptPerLon + origin.x
                    let top = (merc(tileLat(y, n)) - merc(center.latitude)) * ptPerMerc + origin.y
                    let bottom = (merc(tileLat(y + 1, n)) - merc(center.latitude)) * ptPerMerc + origin.y
                    let rect = CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
                    group.addTask {
                        guard let (data, _) = try? await URLSession.shared.data(from: url),
                              let image = NSImage(data: data) else { return nil }
                        return (rect, image)
                    }
                }
            }
            for await tile in group {
                if let tile { tiles.append((tile.0, tile.1)) }
            }
        }

        let base = snap.image
        return NSImage(size: size, flipped: false) { bounds in
            base.draw(in: bounds)
            for t in tiles {
                t.image.draw(in: t.rect, from: .zero, operation: .sourceOver, fraction: 0.7)
            }
            let r: CGFloat = 5
            NSColor(Theme.accent).setFill()
            NSBezierPath(ovalIn: CGRect(x: origin.x - r, y: origin.y - r, width: r * 2, height: r * 2)).fill()
            return true
        }
    }

    // merc is the Web Mercator y for a latitude in degrees.
    private static func merc(_ lat: Double) -> Double {
        log(tan(.pi / 4 + lat * .pi / 360))
    }

    // lat inverts merc.
    private static func lat(_ y: Double) -> Double {
        (2 * atan(exp(y)) - .pi / 2) * 180 / .pi
    }

    // tileY is the row of the tile holding a latitude at n tiles a side.
    private static func tileY(_ lat: Double, _ n: Double) -> Int {
        Int(floor((1 - merc(lat) / .pi) / 2 * n))
    }

    // tileLat is the latitude of a tile row's top edge at n tiles a side.
    private static func tileLat(_ y: Int, _ n: Double) -> Double {
        lat(.pi * (1 - 2 * Double(y) / n))
    }
}
