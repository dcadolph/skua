import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

#if os(iOS)
typealias PlatformColor = UIColor
typealias PlatformViewRepresentable = UIViewRepresentable
#else
typealias PlatformColor = NSColor
typealias PlatformViewRepresentable = NSViewRepresentable
#endif

// Haptics wraps the selection tick used by the scrubber and pickers. On the Mac
// it is the trackpad's alignment tick.
enum Haptics {
    #if os(iOS)
    private static let gen = UISelectionFeedbackGenerator()
    #endif

    // tick fires one selection change when haptics are enabled.
    static func tick() {
        guard UserDefaults.standard.object(forKey: "skua.haptics") as? Bool ?? true else { return }
        #if os(iOS)
        gen.selectionChanged()
        #else
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        #endif
    }
}

extension Color {
    // rgba returns the color's sRGB components.
    var rgba: (r: Double, g: Double, b: Double, a: Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        #if os(iOS)
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        #else
        if let c = NSColor(self).usingColorSpace(.sRGB) {
            c.getRed(&r, green: &g, blue: &b, alpha: &a)
        }
        #endif
        return (r, g, b, a)
    }
}

extension View {
    // inlineTitle keeps a sheet's title small on the phone. The Mac has no
    // inline title mode, so there it changes nothing.
    @ViewBuilder func inlineTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    // capitalizeWords capitalizes each word typed on the phone keyboard.
    @ViewBuilder func capitalizeWords() -> some View {
        #if os(iOS)
        self.textInputAutocapitalization(.words)
        #else
        self
        #endif
    }

    // alwaysEditing keeps a phone list in edit mode so rows show their drag
    // handles. Mac lists reorder by dragging without an edit mode.
    @ViewBuilder func alwaysEditing() -> some View {
        #if os(iOS)
        self.environment(\.editMode, .constant(.active))
        #else
        self
        #endif
    }
}

// FlowLayout places views in rows like words in a paragraph, wrapping to a new
// row when the next view would pass the right edge.
struct FlowLayout: Layout {
    // spacing is the gap between views and between rows.
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    // Row is one line of views and its size.
    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    // arrange breaks the views into rows that fit the width.
    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.items.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(i)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

// SpreadStack stacks views top to bottom, leading edges together, and uses the
// whole height it is given. Views that can grow take the spare height first.
// Whatever is left is shared evenly above, between, and below the views, so a
// card taller than its content spreads out instead of leaving one empty block.
struct SpreadStack: Layout {
    // spacing is the least gap between views.
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        let width = proposal.width ?? sizes.map(\.width).max() ?? 0
        let needed = sizes.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: width, height: max(needed, proposal.height ?? 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var heights = subviews.map {
            $0.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
        }
        let needed = heights.reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1))
        var spare = max(0, bounds.height - needed)

        // Growing views share the spare height, each up to what it will take.
        var room = subviews.indices.map { i in
            subviews[i].sizeThatFits(ProposedViewSize(width: bounds.width, height: .infinity)).height - heights[i]
        }
        var growing = subviews.indices.filter { room[$0] > 0.5 }
        while spare > 0.5, !growing.isEmpty {
            let share = spare / CGFloat(growing.count)
            for i in growing {
                let grow = min(share, room[i])
                heights[i] += grow
                room[i] -= grow
                spare -= grow
            }
            growing.removeAll { room[$0] <= 0.5 }
        }

        let gap = spare / CGFloat(subviews.count + 1)
        var y = bounds.minY + gap
        for (view, height) in zip(subviews, heights) {
            view.place(
                at: CGPoint(x: bounds.minX, y: y),
                proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height + spacing + gap
        }
    }
}

// TypeScaleKey holds the type scale for the environment.
private struct TypeScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    // typeScale multiplies every size set with typeFont. The phone leaves it
    // at one. The Mac dashboard raises it so cards read at desk distance.
    var typeScale: CGFloat {
        get { self[TypeScaleKey.self] }
        set { self[TypeScaleKey.self] = newValue }
    }
}

extension Font.TextStyle {
    // phonePoints is the style's size on the phone at the default text size.
    // The Mac's text styles run about a quarter smaller and ignore the text
    // size setting, so the Mac sizes its text from these.
    var phonePoints: CGFloat {
        switch self {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        @unknown default: 17
        }
    }
}

#if os(iOS)
extension Font.TextStyle {
    // uiStyle is the UIKit name of the style.
    fileprivate var uiStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .callout: .callout
        case .subheadline: .subheadline
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}
#endif

// grownSize grows a size with the reader's text size, the way the text style
// grows. At the default text size and smaller, and always on the Mac, it is
// the size as given.
func grownSize(_ size: CGFloat, relativeTo style: Font.TextStyle, at textSize: DynamicTypeSize) -> CGFloat {
    #if os(iOS)
    guard textSize > .large else { return size }
    let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(textSize))
    return UIFontMetrics(forTextStyle: style.uiStyle).scaledValue(for: size, compatibleWith: traits)
    #else
    return size
    #endif
}

// TextLayout is how a view arranges itself for a text size.
enum TextLayout {
    // across is the usual layout, with things side by side.
    case across
    // rows gives grown words more width, in rows or fewer columns.
    case rows
    // stacked is rows with each mark above its words, so the words get the full width.
    case stacked

    // init picks the layout: across up to the default text size and always on
    // the Mac, rows above it, stacked at the accessibility sizes.
    init(_ textSize: DynamicTypeSize) {
        #if os(iOS)
        self = textSize.isAccessibilitySize ? .stacked : textSize > .large ? .rows : .across
        #else
        self = .across
        #endif
    }

    // chip is the shape behind a few words: a capsule, or at the accessibility
    // sizes, where the words wrap onto many lines, a rounded rectangle.
    func chip(radius: CGFloat = 16) -> AnyShape {
        self == .stacked ? AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous)) : AnyShape(Capsule())
    }
}

// GrownFont sets a point size that grows with the text size and follows the
// environment's type scale.
private struct GrownFont: ViewModifier {
    // size is the point size at the default text size.
    let size: CGFloat
    // style is the text style whose growth the size follows.
    let style: Font.TextStyle
    // weight is the font weight, or nil for regular.
    let weight: Font.Weight?
    // design is the font design, or nil for the default.
    let design: Font.Design?
    @Environment(\.typeScale) private var scale
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        content.font(
            .system(size: grownSize(size, relativeTo: style, at: textSize) * scale, weight: weight, design: design))
    }
}

// GrownWidth sets a column width that grows along with the words in it.
private struct GrownWidth: ViewModifier {
    // width is the width at the default text size.
    let width: CGFloat
    // style is the text style whose growth the width follows.
    let style: Font.TextStyle
    // alignment places the content in the column.
    let alignment: Alignment
    @Environment(\.typeScale) private var scale
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        content.frame(width: grownSize(width, relativeTo: style, at: textSize) * scale, alignment: alignment)
    }
}

// TypeFont sets a font that follows the environment's type scale.
private struct TypeFont: ViewModifier {
    // style is the text style, or nil for a fixed size.
    let style: Font.TextStyle?
    // size is the fixed point size when there is no style.
    let size: CGFloat
    // weight is the font weight, or nil for the style's own.
    let weight: Font.Weight?
    // design is the font design, or nil for the default.
    let design: Font.Design?
    // italic slants the font.
    let italic: Bool
    @Environment(\.typeScale) private var scale

    func body(content: Content) -> some View {
        content.font(italic ? font.italic() : font)
    }

    // font resolves the style or size. A style keeps Dynamic Type on the
    // phone. On the Mac it takes the phone's size times the scale.
    private var font: Font {
        guard let style else {
            return .system(size: size * scale, weight: weight, design: design)
        }
        #if os(iOS)
        if scale == 1 {
            return .system(style, design: design, weight: weight)
        }
        #endif
        let w = weight ?? (style == .headline ? .semibold : nil)
        return .system(size: style.phonePoints * scale, weight: w, design: design)
    }
}

extension View {
    // typeFont sets a text style that follows the type scale.
    func typeFont(
        _ style: Font.TextStyle, weight: Font.Weight? = nil, design: Font.Design? = nil, italic: Bool = false
    ) -> some View {
        modifier(TypeFont(style: style, size: 0, weight: weight, design: design, italic: italic))
    }

    // typeFont sets a fixed point size that follows the type scale.
    func typeFont(
        size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil, italic: Bool = false
    ) -> some View {
        modifier(TypeFont(style: nil, size: size, weight: weight, design: design, italic: italic))
    }

    // typeFont sets a point size that follows the type scale and, above the
    // default text size on the phone, grows the way the text style does.
    func typeFont(
        size: CGFloat, relativeTo style: Font.TextStyle, weight: Font.Weight? = nil, design: Font.Design? = nil
    ) -> some View {
        modifier(GrownFont(size: size, style: style, weight: weight, design: design))
    }

    // grownWidth sets a column width that grows the way the text style does.
    func grownWidth(_ width: CGFloat, relativeTo style: Font.TextStyle, alignment: Alignment = .center) -> some View {
        modifier(GrownWidth(width: width, style: style, alignment: alignment))
    }
}

// MotionGate reports whether looping animation should hold still: under Reduce
// Motion or Low Power Mode, and on the Mac while Skua is not the active app, so
// a window left open in the background costs nothing.
struct MotionGate: DynamicProperty {
    // reduceMotion follows the system's Reduce Motion setting.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(macOS)
    // activeState is inactive while another app is in front.
    @Environment(\.controlActiveState) private var activeState
    #endif

    // paused reports whether animation should stop.
    var paused: Bool {
        if reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled { return true }
        #if os(macOS)
        return activeState == .inactive
        #else
        return false
        #endif
    }
}
