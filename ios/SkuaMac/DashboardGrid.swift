import SwiftUI

// CardSizeKey carries a card's size to DashboardGrid.
struct CardSizeKey: LayoutValueKey {
    static let defaultValue = CardSize()
}

extension View {
    // cardSize tells DashboardGrid how this card may be placed.
    func cardSize(_ size: CardSize) -> some View {
        layoutValue(key: CardSizeKey.self, value: size)
    }
}

// DashboardGrid lays the dashboard's cards out in even columns by
// DashboardPlan, proposing each card the frame the plan gives it.
struct DashboardGrid: Layout {
    // plan holds the column rules.
    var plan = DashboardPlan()

    // Cache holds the frames from the last plan and the width they were made
    // for, so placing the cards does not plan again.
    struct Cache {
        // width is the width the frames were planned for.
        var width: CGFloat = -1
        // frames holds each card's planned frame, in subview order.
        var frames: [CGRect] = []
    }

    // makeCache starts with no plan.
    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    // sizeThatFits is the proposed width and the height of the planned cards.
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.width ?? plan.minColumnWidth
        let frames = frames(subviews, width: width, cache: &cache)
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    // placeSubviews puts each card in its planned frame.
    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
    ) {
        for (view, frame) in zip(subviews, frames(subviews, width: bounds.width, cache: &cache)) {
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    // frames returns the cached plan for a width, planning again when the
    // width changed. A change to any card clears the cache on its own.
    private func frames(_ subviews: Subviews, width: CGFloat, cache: inout Cache) -> [CGRect] {
        if abs(cache.width - width) > 0.5 || cache.frames.count != subviews.count {
            let frames = plan.frames(subviews.map { $0[CardSizeKey.self] }, width: width) { i, w, h in
                subviews[i].sizeThatFits(ProposedViewSize(width: w, height: h)).height
            }
            cache = Cache(width: width, frames: frames)
        }
        return cache.frames
    }
}
