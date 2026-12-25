import ImageIO
import MapKit
import SwiftUI

// RadarMapView renders the radar frames as animated tile overlays on a dark
// map, looping through past and forecast frames.
struct RadarMapView: PlatformViewRepresentable {
    let host: String
    let frames: [RadarFrame]
    // tileColor is the RainViewer path segment for the color scheme and options,
    // "2/1_1" for radar and "0/0_0" for the infrared satellite view.
    let tileColor: String
    let center: CLLocationCoordinate2D
    let playing: Bool
    // recenterToken recenters the map whenever it changes.
    let recenterToken: Int
    @Binding var frameIndex: Int
    // motion stops the loop while nobody is watching.
    private var motion = MotionGate()

    #if os(iOS)
    func makeUIView(context: Context) -> MKMapView {
        makeMap(context: context)
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        sync(map, context: context)
    }

    static func dismantleUIView(_ map: MKMapView, coordinator: Coordinator) {
        coordinator.stop()
    }

    // sizeThatFits takes the offered space, so layout never asks the map for
    // its own size and the two never chase each other.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MKMapView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
    #else
    func makeNSView(context: Context) -> MKMapView {
        makeMap(context: context)
    }

    func updateNSView(_ map: MKMapView, context: Context) {
        sync(map, context: context)
    }

    static func dismantleNSView(_ map: MKMapView, coordinator: Coordinator) {
        coordinator.stop()
    }

    // sizeThatFits takes the offered space, so layout never asks the map for
    // its own size and the two never chase each other.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MKMapView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
    #endif

    // makeMap builds the dark, flat map centered on the place. The coordinator
    // drops the pin and moves both when the place changes.
    private func makeMap(context: Context) -> MKMapView {
        let map = MKMapView()
        #if os(iOS)
        map.overrideUserInterfaceStyle = .dark
        #else
        map.appearance = NSAppearance(named: .darkAqua)
        #endif
        // The muted style drops land-cover color and dims the roads, so the
        // radar colors are what stand out.
        map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsCompass = false
        map.pointOfInterestFilter = .excludingAll
        map.delegate = context.coordinator
        // Closer than this the radar is only a blur of a few squares.
        map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 60_000)
        map.region = MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: 5.5, longitudeDelta: 5.5))
        return map
    }

    // sync hands the latest SwiftUI state to the coordinator.
    private func sync(_ map: MKMapView, context: Context) {
        context.coordinator.sync(
            map: map, host: host, frames: frames, tileColor: tileColor,
            playing: playing && !motion.paused,
            index: $frameIndex, center: center, recenterToken: recenterToken)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    // Coordinator drives the frame loop and swaps tile overlays without
    // flicker: the next frame is added beneath, then the old one removed.
    final class Coordinator: NSObject, MKMapViewDelegate {
        private var timer: Timer?
        private var host = ""
        private var frames: [RadarFrame] = []
        private var tileColor = "2/1_1"
        private var current: RadarTiles?
        // held counts the steps the loop has waited for a frame to load.
        private var held = 0
        private weak var map: MKMapView?
        private var index: Binding<Int>?
        private var shown = -1
        private var lastRecenterToken = 0
        private var lastCenter: CLLocationCoordinate2D?

        // sync applies the latest SwiftUI state to the map.
        func sync(
            map: MKMapView, host: String, frames: [RadarFrame], tileColor: String,
            playing: Bool, index: Binding<Int>, center: CLLocationCoordinate2D, recenterToken: Int
        ) {
            self.map = map
            self.index = index
            self.tileColor = tileColor
            if self.host != host || self.frames.map(\.path) != frames.map(\.path) {
                self.host = host
                self.frames = frames
                shown = -1
                show(frame: min(index.wrappedValue, max(0, frames.count - 1)))
            }
            if index.wrappedValue != shown {
                show(frame: index.wrappedValue)
            }
            if center.latitude != lastCenter?.latitude || center.longitude != lastCenter?.longitude {
                // A new place moves the pin and the view to it.
                let moved = lastCenter != nil
                lastCenter = center
                map.removeAnnotations(map.annotations)
                let pin = MKPointAnnotation()
                pin.coordinate = center
                map.addAnnotation(pin)
                if moved {
                    map.setRegion(
                        MKCoordinateRegion(
                            center: center,
                            span: MKCoordinateSpan(latitudeDelta: 5.5, longitudeDelta: 5.5)),
                        animated: false)
                }
            }
            if recenterToken != lastRecenterToken {
                lastRecenterToken = recenterToken
                map.setRegion(
                    MKCoordinateRegion(
                        center: center,
                        span: MKCoordinateSpan(latitudeDelta: 5.5, longitudeDelta: 5.5)),
                    animated: true)
            }
            if playing, timer == nil {
                timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
                    self?.advance()
                }
            } else if !playing {
                timer?.invalidate()
                timer = nil
            }
        }

        // advance steps to the next frame, looping. It waits for the frame on
        // screen to load, but not for long, so a lost tile cannot stop the loop.
        private func advance() {
            guard !frames.isEmpty else { return }
            if let current, !current.isLoaded, held < 5 {
                held += 1
                return
            }
            held = 0
            let next = ((index?.wrappedValue ?? 0) + 1) % frames.count
            index?.wrappedValue = next
            show(frame: next)
        }

        // show swaps the visible overlay to the given frame.
        func show(frame i: Int) {
            guard let map, frames.indices.contains(i) else { return }
            shown = i
            let f = frames[i]
            let overlay = RadarTiles(
                urlTemplate: "\(host)\(f.path)/512/{z}/{x}/{y}/\(tileColor).png")
            overlay.tileSize = CGSize(width: 512, height: 512)
            map.addOverlay(overlay, level: .aboveLabels)
            if let old = current { retire(old, for: overlay, tries: 0) }
            current = overlay
        }

        // retire removes a frame once the next one has loaded, so the radar
        // never blinks off between them, or after about three seconds.
        private func retire(_ old: RadarTiles, for next: RadarTiles, tries: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, tries < 12, !next.isLoaded, current === next else {
                    self?.map?.removeOverlay(old)
                    return
                }
                retire(old, for: next, tries: tries + 1)
            }
        }

        // stop tears the loop down.
        func stop() {
            timer?.invalidate()
            timer = nil
        }

        // mapView renders tile overlays at radar opacity.
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tiles = overlay as? MKTileOverlay {
                let r = MKTileOverlayRenderer(tileOverlay: tiles)
                r.alpha = 0.7
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        // mapView styles the location pin as an accent dot.
        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            let id = "loc"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: id)
                ?? MKAnnotationView(annotation: annotation, reuseIdentifier: id)
            view.annotation = annotation
            let size: CGFloat = 14
            let dot = CGRect(x: 2, y: 2, width: size - 4, height: size - 4)
            #if os(iOS)
            view.image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
                UIColor(Theme.accent).setFill()
                UIBezierPath(ovalIn: dot).fill()
            }
            #else
            view.image = NSImage(size: CGSize(width: size, height: size), flipped: false) { _ in
                NSColor(Theme.accent).setFill()
                NSBezierPath(ovalIn: dot).fill()
                return true
            }
            #endif
            return view
        }
    }
}

// RadarTimeline is the scrubber under the radar: a track that turns accent where
// the forecast frames begin, a draggable thumb, and the span's start and end.
struct RadarTimeline: View {
    let frames: [RadarFrame]
    @Binding var index: Int
    @Binding var playing: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(spacing: 5) {
            GeometryReader { geo in
                let width = geo.size.width
                let steps = max(1, frames.count - 1)
                let clamped = CGFloat(min(max(0, index), steps))
                let thumbX = width * clamped / CGFloat(steps)
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.muted.opacity(0.25)).frame(height: 4)
                    if let nowFrac = nowFraction {
                        Capsule().fill(Theme.accent.opacity(0.45))
                            .frame(width: max(0, width * (1 - nowFrac)), height: 4)
                            .offset(x: width * nowFrac)
                        Rectangle().fill(Theme.text.opacity(0.6))
                            .frame(width: 2, height: 16)
                            .offset(x: min(max(0, width * nowFrac - 1), width - 2))
                    }
                    Circle().fill(Theme.accent)
                        .frame(width: 16, height: 16)
                        .shadow(color: .black.opacity(0.4), radius: 2)
                        .offset(x: min(max(0, thumbX - 8), width - 16))
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            playing = false
                            let frac = max(0, min(1, value.location.x / max(1, width)))
                            let i = Int((frac * CGFloat(steps)).rounded())
                            if i != index { index = i; Haptics.tick() }
                        }
                )
            }
            .frame(height: 22)
            HStack {
                Text(timeText(frames.first))
                Spacer()
                Text(timeText(frames.last))
            }
            .font(.system(size: grownSize(10, relativeTo: .caption, at: textSize), design: .monospaced))
            .foregroundStyle(Theme.muted)
        }
    }

    // nowFraction is where the forecast frames begin, from zero to one, or nil
    // when there are none, as with satellite.
    private var nowFraction: CGFloat? {
        guard let first = frames.firstIndex(where: { $0.future }) else { return nil }
        return CGFloat(first) / CGFloat(max(1, frames.count - 1))
    }

    // timeText formats a frame's time, or empty when absent.
    private func timeText(_ frame: RadarFrame?) -> String {
        frame?.time.placeTime ?? ""
    }
}

// RadarTiles draws the radar at any zoom. The radar service stops at one zoom
// level and answers closer ones with a picture of an error, so closer tiles are
// cut from the closest one it has.
final class RadarTiles: MKTileOverlay {
    // deepest is the closest zoom level the service draws.
    static let deepest = 7

    // cache holds fetched tiles by address, so the loop and the closer zooms
    // fetch each one once.
    private static let cache: NSCache<NSString, NSData> = {
        let c = NSCache<NSString, NSData>()
        c.totalCostLimit = 48 << 20
        return c
    }()

    private let lock = NSLock()
    // asked and answered count the tiles the map wanted and got.
    private var asked = 0
    private var answered = 0

    // isLoaded reports whether every tile the map asked for has arrived.
    var isLoaded: Bool { lock.withLock { asked > 0 && asked == answered } }

    // source finds the tile a closer one is cut from, and the part to cut, as
    // fractions of its width and height from the top left.
    static func source(of path: MKTileOverlayPath) -> (path: MKTileOverlayPath, part: CGRect) {
        guard path.z > deepest else { return (path, CGRect(x: 0, y: 0, width: 1, height: 1)) }
        let n = 1 << (path.z - deepest)
        var from = path
        (from.x, from.y, from.z) = (path.x / n, path.y / n, deepest)
        let side = 1 / CGFloat(n)
        return (from, CGRect(x: CGFloat(path.x % n) * side, y: CGFloat(path.y % n) * side, width: side, height: side))
    }

    // cut enlarges one part of a tile to a whole tile, nil when it cannot be read.
    static func cut(_ data: Data, part: CGRect) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { return nil }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let crop = CGRect(x: part.minX * w, y: part.minY * h, width: part.width * w, height: part.height * h)
        guard let piece = image.cropping(to: crop),
            let ctx = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(piece, in: CGRect(x: 0, y: 0, width: w, height: h))
        let out = NSMutableData()
        guard let whole = ctx.makeImage(),
            let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, whole, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    // loadTile fetches a tile, or cuts it from the closest one there is.
    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        lock.withLock { asked += 1 }
        let (from, part) = Self.source(of: path)
        let finish = { [weak self] (data: Data?, error: Error?) in
            result(path.z > Self.deepest ? data.flatMap { Self.cut($0, part: part) } : data, error)
            guard let self else { return }
            lock.withLock { self.answered += 1 }
        }
        let key = url(forTilePath: from).absoluteString as NSString
        if let kept = Self.cache.object(forKey: key) {
            finish(kept as Data, nil)
            return
        }
        super.loadTile(at: from) { data, error in
            if let data { Self.cache.setObject(data as NSData, forKey: key, cost: data.count) }
            finish(data, error)
        }
    }
}
