import SwiftUI
import WidgetKit

// Slot is the shape and look a complication draws in: its family, and
// whether the face is tinted. A face renders widgets in full color or
// accented; the watch has no vibrant mode. The debug gallery forces a slot
// to lay out shapes and tinted looks that only a face would otherwise show.
struct Slot {
    // family is the complication's shape.
    let family: WidgetFamily
    // accented reports a tinted face, where the system recolors the content
    // and only the accent group takes the face's color.
    let accented: Bool
    // galleryTint is the tinted face's color, set only by the debug gallery,
    // which draws the system's recoloring itself.
    var galleryTint: Color? = nil
    // gallery reports a debug gallery drawing rather than a face.
    var gallery: Bool = false

    // paint returns a color on a full color face and the primary style on a
    // tinted one, where a fixed color would only muddy the face's tint.
    func paint(_ c: Color) -> AnyShapeStyle {
        accented ? AnyShapeStyle(.primary) : AnyShapeStyle(c)
    }

    // look is the slot's look for the design views: tinted on a tinted face,
    // with the tint drawn in when the gallery stands in for the face.
    var look: GaugeLook {
        GaugeLook(accented: accented, previewTint: accented && gallery ? galleryTint : nil)
    }

    // ramp returns a gauge's colors on a full color face. On a tinted face
    // the system recolors the gauge, which the gallery shows in its tint.
    func ramp(_ colors: [Color]) -> AnyShapeStyle {
        if accented, let galleryTint { return AnyShapeStyle(galleryTint) }
        return AnyShapeStyle(Gradient(colors: colors.isEmpty ? [.white] : colors))
    }
}

// ForcedSlotKey carries a slot the gallery forces on a complication view.
private struct ForcedSlotKey: EnvironmentKey {
    static let defaultValue: Slot? = nil
}

extension EnvironmentValues {
    // forcedSlot is the slot the gallery forces, nil on a real face.
    var forcedSlot: Slot? {
        get { self[ForcedSlotKey.self] }
        set { self[ForcedSlotKey.self] = newValue }
    }
}

// SlotReader hands its content the slot it draws in: the face's own, or the
// one the gallery forces.
struct SlotReader<Content: View>: View {
    // content draws the complication for a slot.
    @ViewBuilder let content: (Slot) -> Content
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.forcedSlot) private var forced

    var body: some View {
        content(forced ?? Slot(family: family, accented: mode == .accented))
    }
}

extension View {
    // accent puts a view in the accent group, which takes the tinted face's
    // color, and shows that color in the gallery.
    func accent(_ slot: Slot) -> some View {
        widgetAccentable().foregroundStyle(slot.accented && slot.gallery ? AnyShapeStyle(slot.galleryTint ?? .white) : AnyShapeStyle(.primary))
    }
}

extension Image {
    // art draws a picture that a tinted face shows in grays rather than as
    // a flat silhouette, as the gallery does too.
    @ViewBuilder
    func art(_ slot: Slot) -> some View {
        if slot.gallery && slot.accented {
            resizable().widgetAccentedRenderingMode(.desaturated).scaledToFill().grayscale(1)
        } else {
            resizable().widgetAccentedRenderingMode(.desaturated).scaledToFill()
        }
    }
}

// CornerLabel is what curves along a corner complication's inner edge.
enum CornerLabel {
    // text is a curved line of text.
    case text(String)
    // gauge is a curved gauge with its end labels.
    case gauge(MetricGauge)
}

// CornerSlotView draws a corner complication: the content in the corner and
// the label curved along its inner edge. On a face the system curves the
// label; the gallery draws the curve itself to show the same layout.
struct CornerSlotView<Center: View>: View {
    // slot is the slot drawn in.
    let slot: Slot
    // label is the curved label.
    let label: CornerLabel
    // center is the corner's content.
    @ViewBuilder let center: () -> Center

    var body: some View {
        if slot.gallery {
            GalleryCorner(slot: slot, label: label, center: center)
        } else {
            center()
                .widgetCurvesContent()
                .widgetLabel {
                    switch label {
                    case .text(let s):
                        Text(s)
                    case .gauge(let g):
                        Gauge(value: g.fraction) {
                            Text("")
                        } currentValueLabel: {
                            Text("")
                        } minimumValueLabel: {
                            Text(g.low ?? "")
                        } maximumValueLabel: {
                            Text(g.high ?? "")
                        }
                        .tint(slot.ramp(g.stops))
                    }
                }
        }
    }
}

// GalleryCorner draws a corner slot as the top left of a watch screen: the
// content in the corner and the label on an arc around the screen's middle,
// the way the face curves it.
struct GalleryCorner<Center: View>: View {
    // slot is the slot drawn in.
    let slot: Slot
    // label is the curved label.
    let label: CornerLabel
    // center is the corner's content.
    @ViewBuilder let center: () -> Center

    // tile is the side of the drawn corner of the screen.
    static var tile: CGFloat { 84 }
    // mid is the screen's middle in the tile's coordinates.
    private let mid = CGPoint(x: 99, y: 121)
    // radius is the arc the label follows.
    private let radius: CGFloat = 92
    // from and to are the arc's ends, in degrees, lower left to upper right.
    private let from = 213.0, to = 251.0

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 34)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                .frame(width: 198, height: 242)
            center()
                .font(.title3)
                .frame(width: 38, height: 38)
                .position(x: 25, y: 27)
            switch label {
            case .text(let s):
                curvedText(s)
            case .gauge(let g):
                curvedGauge(g)
            }
        }
        .frame(width: Self.tile, height: Self.tile, alignment: .topLeading)
        .clipped()
    }

    // point is where an angle lands on the arc.
    private func point(_ deg: Double, _ r: CGFloat) -> CGPoint {
        CGPoint(x: mid.x + r * cos(deg * .pi / 180), y: mid.y + r * sin(deg * .pi / 180))
    }

    // curvedText sets each character along the arc, centered on it.
    private func curvedText(_ s: String) -> some View {
        let chars = Array(s.uppercased())
        let step = 5.6 / Double(radius) * 180 / .pi
        let start = (from + to) / 2 - step * Double(chars.count - 1) / 2
        return ZStack {
            ForEach(Array(chars.enumerated()), id: \.offset) { i, ch in
                let a = start + step * Double(i)
                Text(String(ch))
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .rotationEffect(.degrees(a + 90))
                    .position(point(a, radius))
            }
        }
        .accent(slot)
    }

    // along spreads a gauge's colors from the arc's start to its end, as a
    // face does, or gives the tinted face's color.
    private func along(_ stops: [Color]) -> AnyShapeStyle {
        if slot.accented, let tint = slot.galleryTint { return AnyShapeStyle(tint) }
        let a = point(from + 7, radius), b = point(to - 7, radius)
        return AnyShapeStyle(LinearGradient(
            colors: stops.isEmpty ? [.white] : stops,
            startPoint: UnitPoint(x: a.x / Self.tile, y: a.y / Self.tile),
            endPoint: UnitPoint(x: b.x / Self.tile, y: b.y / Self.tile)))
    }

    // curvedGauge draws the gauge's track and fill along the arc, with its
    // end labels.
    private func curvedGauge(_ g: MetricGauge) -> some View {
        let track = Path { p in
            p.addArc(center: mid, radius: radius, startAngle: .degrees(from + 7), endAngle: .degrees(to - 7), clockwise: false)
        }
        return ZStack {
            track.stroke(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            track.trim(from: 0, to: max(0.02, g.fraction))
                .stroke(along(g.stops), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .widgetAccentable()
            if let low = g.low {
                Text(low).font(.system(size: 8, weight: .semibold)).position(point(from, radius))
            }
            if let high = g.high {
                Text(high).font(.system(size: 8, weight: .semibold)).position(point(to, radius))
            }
        }
        .frame(width: Self.tile, height: Self.tile)
    }
}
