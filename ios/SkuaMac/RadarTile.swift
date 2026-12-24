import MapKit
import SwiftUI

// RadarTile is the radar as a dashboard card: a still of the newest frame over
// the shown place, the live loop while the pointer rests on it, the frame's
// time, and a click through to the full Radar page. The live map engine redraws
// for as long as it is on screen, so the card only holds one while hovered.
struct RadarTile: View {
    let radar: Radar
    @ObservedObject var store: WeatherStore
    @State private var frame = 0
    // hovering plays the live loop while the pointer is over the card.
    @State private var hovering = false
    // still is the rendered picture of the newest frame.
    @State private var still: NSImage?
    // size is the card's size, which the still is rendered to.
    @State private var size: CGSize = .zero

    // height is the tile's height, the same as a tall card's.
    private static let height: CGFloat = 320

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.35)
            if let still {
                Image(nsImage: still)
                    .resizable()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if hovering, let at = store.coordinate {
                RadarMapView(
                    host: radar.host, frames: radar.frames, tileColor: "2/1_1",
                    center: at, playing: true, recenterToken: 0, frameIndex: $frame)
                    .allowsHitTesting(false)
            }
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .center)
                .allowsHitTesting(false)
            Label("Radar", systemImage: "dot.radiowaves.left.and.right")
                .typeFont(size: 15, weight: .semibold)
                .foregroundStyle(.white)
                .padding(14)
            // The frame's time sits at the foot, leaving the top-right corner
            // to the card's fold button.
            HStack(alignment: .center) {
                if radar.frames.indices.contains(frame) {
                    let f = radar.frames[frame]
                    Text(f.future ? "Forecast \(f.time.placeTime)" : f.time.placeTime)
                        .typeFont(size: 12, weight: .medium)
                        .foregroundStyle(.white)
                        .monospacedDigit()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.45), in: Capsule())
                }
                Spacer()
                Text("Open Radar")
                    .typeFont(size: 11, weight: .semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.45), in: Capsule())
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.hair, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 20))
        .onTapGesture { MacNavigation.shared.page = .radar }
        .onHover { inside in
            hovering = inside
            if !inside { frame = latest }
        }
        .onAppear { frame = latest }
        .onChange(of: radar.frames.map(\.path)) { if !hovering { frame = latest } }
        .task(id: stillKey) {
            // A short wait lets a window resize settle before rendering.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, radar.frames.indices.contains(latest), let at = store.coordinate else { return }
            let image = await RadarStill.render(
                host: radar.host, path: radar.frames[latest].path,
                center: at, size: size)
            if !Task.isCancelled, let image { still = image }
        }
        .help("Open the full radar")
        .accessibilityAddTraits(.isButton)
    }

    // latest is the newest observed frame, the one that shows the rain now.
    private var latest: Int {
        radar.frames.lastIndex { !$0.future } ?? max(0, radar.frames.count - 1)
    }

    // stillKey changes whenever the still needs rendering again: a new frame,
    // another place, or a new card size.
    private var stillKey: String {
        let path = radar.frames.indices.contains(latest) ? radar.frames[latest].path : ""
        let at = store.coordinate.map { "\($0.latitude)|\($0.longitude)" } ?? ""
        return "\(path)|\(at)|\(Int(size.width))x\(Int(size.height))"
    }
}
