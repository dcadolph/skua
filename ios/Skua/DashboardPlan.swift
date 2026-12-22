import CoreGraphics

// CardSpan is how many columns a card asks for.
enum CardSpan {
    // one takes a single column.
    case one
    // two takes two columns on a page of three or more when it can land flush.
    case two
}

// CardSize is what a card tells the desktop dashboard about itself.
struct CardSize {
    // span is how many columns the card asks for.
    var span: CardSpan = .one
    // stretch is the share of its natural height the card may gain first to
    // bring a column's foot level with the others. Cards that scale, such as
    // charts, take the gap before cards that only spread their rows apart.
    var stretch: CGFloat = 0
    // elastic makes the card's height follow the card beside it, held to a
    // map's shape. Only the radar uses it.
    var elastic = false
    // folded marks a folded card, which sits on a shelf at the foot.
    var folded = false
    // firm marks a card that only gains empty room when it grows, so the
    // other cards in its column take the gap first.
    var firm = false
    // trailing marks a card that runs down the last column beside the others
    // and fits itself to their height, dropping what does not fit. Only the
    // wildlife card uses it.
    var trailing = false
    // group is the card's group on the page. Cards of one group keep their
    // order down the page when the plan rebalances the columns.
    var group: Int?

    // bar is a folded card: one column on the shelf, its own height.
    static let bar = CardSize(folded: true)
    // radar leads the page two columns wide, as tall as its neighbor.
    static let radar = CardSize(span: .two, elastic: true)

    // of looks up the size of a catalog kind. Charts, curves, and arcs scale
    // into spare height; lists and numbers do not.
    static func of(_ kind: String, group: Int? = nil) -> CardSize {
        var size = switch kind {
        case "graph": CardSize(span: .two, stretch: 1)
        case "gauges": CardSize(stretch: 0.3)
        case "daily", "sun", "tides": CardSize(stretch: 0.3)
        case "moon", "details": CardSize(stretch: 0.25)
        case "flight": CardSize(firm: true)
        case "wildlife": CardSize(stretch: 0.1, trailing: true)
        default: CardSize()
        }
        size.group = group
        return size
    }
}

// DashboardPlan flows cards into even columns like a newspaper and returns
// each card's frame. Cards keep the order they are given, and each goes under
// the column that has the most room, so short cards stack beside tall ones. A
// wide card takes two columns where both end level. A last row that leaves
// columns empty widens its cards to share the width at one height. A foot pass
// then grows the cards in every column so all columns end on one line: cards
// that scale take the gap first, and the rest is shared by height, each card
// spreading its rows into what it gains. When another way to deal the cards
// into the columns leaves clearly less blank space, with each group still in
// order, the plan takes it. A trailing card takes the last column from the
// top, as tall as the other columns, and they grow to meet it only when it
// cannot fit in less. Folded cards sit in a row of their own under the
// columns. Cards that measure zero height take no space.
struct DashboardPlan {
    // minColumnWidth is the narrowest a column may get before one is dropped.
    var minColumnWidth: CGFloat = 340
    // maxColumns caps the columns on very wide windows.
    var maxColumns = 4
    // spacing is the gutter between columns and between cards.
    var spacing: CGFloat = 18
    // orderSlack is how far a column may stand below the shortest and still
    // take the next card, so cards read left to right when columns are close.
    var orderSlack: CGFloat = 24
    // radarMin is the least height the radar is given.
    var radarMin: CGFloat = 320
    // dealMargin is how much less blank space another deal must leave to
    // replace the plain one, so near ties keep the plain order.
    var dealMargin: CGFloat = 24
    // footWeight is what each point of column height costs a deal beside
    // the blank space it leaves, so of two even deals the shorter wins.
    var footWeight: CGFloat = 0.25
    // firmWeight is how much worse blank space is under a firm card, which
    // shows it as an empty foot, than spread through cards that scale.
    var firmWeight: CGFloat = 4
    // maxDeals caps the deals tried, so a long page plans quickly.
    var maxDeals = 6561

    // Measure returns the height a card takes at a width, given a height to
    // fit into, or nil to ask for its natural height.
    typealias Measure = (_ card: Int, _ width: CGFloat, _ height: CGFloat?) -> CGFloat

    // Placed is a card in a column that may still grow at the foot pass:
    // room is what it may take first, height what it measured.
    private struct Placed {
        // card is the card's index.
        var card: Int
        // room is what the card may still gain before others share the rest.
        var room: CGFloat
        // height is the card's measured height.
        var height: CGFloat
        // firm marks a card that gives way to the others in its column.
        var firm: Bool
    }

    // Columns is the state of a run of columns while cards flow into them.
    private struct Columns {
        // tops is where the next card in each column would start.
        var tops: [CGFloat]
        // tails holds each column's cards that may grow at the foot pass.
        var tails: [[Placed]]
        // wideEnds holds the wide card that ends each column, if one does.
        var wideEnds: [Int?]

        // init makes count empty columns.
        init(count: Int) {
            tops = [CGFloat](repeating: 0, count: count)
            tails = [[Placed]](repeating: [], count: count)
            wideEnds = [Int?](repeating: nil, count: count)
        }

        // foot is the line under the lowest column, gutter included.
        var foot: CGFloat { tops.max() ?? 0 }
    }

    // columns is how many columns a width holds and how many the plan uses
    // for the shown cards: never more than they ask for, and never under two
    // where two fit, so a lone card is not stretched wide.
    func columns(width: CGFloat, sizes: [CardSize]) -> Int {
        let fit = min(maxColumns, max(1, Int((width + spacing) / (minColumnWidth + spacing))))
        let shelf = sizes.filter(\.folded).count
        let asked = sizes.filter { !$0.folded }.reduce(0) { $0 + ($1.span == .two ? 2 : 1) }
        return min(fit, max(min(2, fit), asked, shelf == 0 ? 0 : min(shelf, fit)))
    }

    // frames computes every card's frame, in card order. A card that
    // measures zero height gets a zero frame.
    func frames(_ sizes: [CardSize], width: CGFloat, measure: Measure) -> [CGRect] {
        var out = [CGRect](repeating: .zero, count: sizes.count)
        let fit = min(maxColumns, max(1, Int((width + spacing) / (minColumnWidth + spacing))))
        let colW = { (n: Int) in (width - self.spacing * CGFloat(n - 1)) / CGFloat(n) }

        // Measure at the widest column count first only to learn which cards
        // show, then size the columns for them.
        let probe = sizes.indices.map { measure($0, colW(fit), nil) }
        let shown = sizes.indices.filter { probe[$0] > 0 && !sizes[$0].folded }
        let shelf = sizes.indices.filter { probe[$0] > 0 && sizes[$0].folded }
        let n = columns(width: width, sizes: (shown + shelf).map { sizes[$0] })
        let w = colW(n)
        let x = { (c: Int) in CGFloat(c) * (w + self.spacing) }
        let wideOK = n >= 3

        var cols: Columns
        let trailing = shown.last { sizes[$0].trailing }
        if n >= 2, shown.count > 1, let t = trailing {
            // The other cards fill the leading columns. The trailing card runs
            // down the last one, fitted to their height, or grows them to its
            // own least height when it cannot fit in theirs.
            let others = shown.filter { $0 != t }
            var used: [CardSize]
            (cols, used) = deal(
                others, from: Columns(count: n - 1), sizes: sizes, w: w, wideOK: wideOK, measure: measure,
                out: &out)
            let line = cols.foot - spacing
            let full = measure(t, w, nil)
            if full >= line {
                let h = max(line, measure(t, w, line))
                out[t] = CGRect(x: x(n - 1), y: 0, width: w, height: h)
                level(&cols, foot: h + spacing, sizes: used, out: &out)
            } else {
                // A short trailing card heads the last column, and the others
                // flow under it too, so its column holds no hole.
                out = [CGRect](repeating: .zero, count: sizes.count)
                var base = Columns(count: n)
                out[t] = CGRect(x: x(n - 1), y: 0, width: w, height: full)
                base.tops[n - 1] = full + spacing
                base.tails[n - 1] = [
                    Placed(card: t, room: full * sizes[t].stretch, height: full, firm: sizes[t].firm),
                ]
                (cols, used) = deal(
                    others, from: base, sizes: sizes, w: w, wideOK: wideOK, measure: measure, out: &out)
                level(&cols, foot: cols.foot, sizes: used, out: &out)
            }
        } else {
            let used: [CardSize]
            (cols, used) = deal(
                shown, from: Columns(count: n), sizes: sizes, w: w, wideOK: wideOK, measure: measure, out: &out)
            level(&cols, foot: cols.foot, sizes: used, out: &out)
        }

        // The shelf holds the folded cards left to right under the columns.
        var y = cols.foot
        for row in stride(from: 0, to: shelf.count, by: n) {
            let bars = shelf[row..<min(row + n, shelf.count)]
            let heights = bars.map { measure($0, w, nil) }
            for (c, (card, h)) in zip(bars, heights).enumerated() {
                out[card] = CGRect(x: x(c), y: y, width: w, height: h)
            }
            y += (heights.max() ?? 0) + spacing
        }
        return out.map { $0.integral }
    }

    // deal flows cards into columns as they stand, and flows them again with
    // the wide cards that are not elastic held to one column, keeping that
    // second plan when it leaves less blank space by dealMargin. It returns
    // the columns and the sizes the kept plan used.
    private func deal(
        _ cards: [Int], from base: Columns, sizes: [CardSize], w: CGFloat, wideOK: Bool, measure: Measure,
        out: inout [CGRect]
    ) -> (Columns, [CardSize]) {
        var cols = base
        flow(cards, into: &cols, sizes: sizes, w: w, wideOK: wideOK, measure: measure, out: &out)
        let narrowable = cards.filter { sizes[$0].span == .two && !sizes[$0].elastic }
        guard wideOK, !narrowable.isEmpty else { return (cols, sizes) }
        var narrow = sizes
        for i in narrowable { narrow[i].span = .one }
        var other = base
        var otherOut = out
        flow(cards, into: &other, sizes: narrow, w: w, wideOK: wideOK, measure: measure, out: &otherOut)
        guard score(other) < score(cols) - dealMargin else { return (cols, sizes) }
        out = otherOut
        return (other, narrow)
    }

    // score is the blank space columns would show once leveled, by cost.
    private func score(_ cols: Columns) -> CGFloat {
        cost(
            tops: cols.tops, room: cols.tails.map { $0.reduce(0) { $0 + $1.room } },
            soft: cols.tails.map { $0.contains { !$0.firm } })
    }

    // cost is the gap each column cannot take up by scaling its cards,
    // counted firmWeight times where only firm cards or none would have to
    // spread, plus footWeight for each point of the tallest column.
    private func cost(tops: [CGFloat], room: [CGFloat], soft: [Bool]) -> CGFloat {
        let foot = tops.max() ?? 0
        var total = foot * footWeight
        for c in tops.indices {
            total += max(0, foot - tops[c] - room[c]) * (soft[c] ? 1 : firmWeight)
        }
        return total
    }

    // flow places cards in order into a run of columns of width w that starts
    // at the left edge, each under the column with the most room, and widens
    // a last row that leaves columns empty across the run.
    private func flow(
        _ cards: [Int], into cols: inout Columns, sizes: [CardSize], w: CGFloat, wideOK: Bool,
        measure: Measure, out: inout [CGRect]
    ) {
        let n = cols.tops.count
        let x = { (c: Int) in CGFloat(c) * (w + self.spacing) }
        // rowStart is where the last level row began: the first card placed
        // while every column ended on one line.
        var rowStart: (order: Int, y: CGFloat)?
        // runStart is where the cards after the last wide one began, and the
        // columns as they stood then.
        var runStart = (order: 0, cols: cols)

        for (order, i) in cards.enumerated() {
            let size = sizes[i]
            if let low = cols.tops.min(), let high = cols.tops.max(), high - low < 0.5 {
                rowStart = (order, high)
            }
            if size.span == .two, wideOK, n >= 2, let pick = flushPair(cols) {
                grow(&cols.tails[pick.low], by: pick.hole, frames: &out)
                let wide = 2 * w + spacing
                let h = size.elastic
                    ? elastic(width: wide, beside: cards.dropFirst(order + 1).first, colW: w, measure: measure)
                    : measure(i, wide, nil)
                out[i] = CGRect(x: x(pick.column), y: pick.y, width: wide, height: h)
                for c in [pick.column, pick.column + 1] {
                    cols.tops[c] = pick.y + h + spacing
                    cols.tails[c] = []
                    cols.wideEnds[c] = i
                }
                runStart = (order + 1, cols)
                continue
            }
            let least = cols.tops.min() ?? 0
            let c = cols.tops.firstIndex { $0 <= least + orderSlack } ?? 0
            let h = size.elastic
                ? elastic(width: w, beside: cards.dropFirst(order + 1).first, colW: w, measure: measure)
                : measure(i, w, nil)
            out[i] = CGRect(x: x(c), y: cols.tops[c], width: w, height: h)
            cols.tops[c] += h + spacing
            cols.tails[c].append(Placed(card: i, room: h * size.stretch, height: h, firm: size.firm))
            cols.wideEnds[c] = nil
        }

        // Last row: cards that began a level row and never wrapped share the
        // run's width evenly at the tallest one's height, so no column stands
        // empty beside them.
        if let start = rowStart {
            let row = Array(cards[start.order...])
            let single = row.allSatisfy { abs(out[$0].minY - start.y) < 0.5 && sizes[$0].span == .one }
            if single, row.count < n {
                let k = row.count
                let runW = CGFloat(n) * w + spacing * CGFloat(n - 1)
                let rw = (runW - spacing * CGFloat(k - 1)) / CGFloat(k)
                let rh = row.map { measure($0, rw, nil) }.max() ?? 0
                for (j, card) in row.enumerated() {
                    out[card] = CGRect(x: CGFloat(j) * (rw + spacing), y: start.y, width: rw, height: rh)
                }
                cols = Columns(count: n)
                cols.tops = [CGFloat](repeating: start.y + rh + spacing, count: n)
                return
            }
        }
        rebalance(Array(cards[runStart.order...]), from: runStart.cols, into: &cols, sizes: sizes, w: w, out: &out)
    }

    // rebalance tries every way to deal a run of one-column cards into the
    // columns as they stood before it, keeping each group's cards in order
    // down the page, and keeps the deal that leaves the least blank space when
    // it beats the plain deal by dealMargin.
    private func rebalance(
        _ run: [Int], from base: Columns, into cols: inout Columns, sizes: [CardSize], w: CGFloat,
        out: inout [CGRect]
    ) {
        let n = base.tops.count
        guard n >= 2, run.count >= 2, !run.contains(where: { sizes[$0].elastic }),
            pow(Double(n), Double(run.count)) <= Double(maxDeals)
        else { return }
        let heights = run.map { out[$0].height }
        let plain = run.map { Int((out[$0].minX / (w + spacing)).rounded()) }
        let plainCost = blank(plain, run: run, heights: heights, from: base, sizes: sizes)
        var best = (cost: plainCost, deal: plain)
        var deal = [Int](repeating: 0, count: run.count)
        var tops = [CGFloat](repeating: 0, count: run.count)

        // search deals card k onward, given where the earlier cards went.
        func search(_ k: Int, _ columnTops: [CGFloat]) {
            if k == run.count {
                let cost = blank(deal, run: run, heights: heights, from: base, sizes: sizes)
                if cost < best.cost { best = (cost, deal) }
                return
            }
            for c in 0..<n {
                let top = columnTops[c]
                let group = sizes[run[k]].group
                let early = (0..<k).contains { j in
                    group != nil && sizes[run[j]].group == group && tops[j] > top + 0.5
                }
                if early { continue }
                deal[k] = c
                tops[k] = top
                var next = columnTops
                next[c] += heights[k] + spacing
                search(k + 1, next)
            }
        }
        search(0, base.tops)

        guard best.deal != plain, best.cost < plainCost - dealMargin else { return }
        cols = base
        for (k, i) in run.enumerated() {
            let c = best.deal[k]
            out[i] = CGRect(x: CGFloat(c) * (w + spacing), y: cols.tops[c], width: w, height: heights[k])
            cols.tops[c] += heights[k] + spacing
            cols.tails[c].append(
                Placed(card: i, room: heights[k] * sizes[i].stretch, height: heights[k], firm: sizes[i].firm))
            cols.wideEnds[c] = nil
        }
    }

    // blank scores a deal of a run into the columns by cost.
    private func blank(
        _ deal: [Int], run: [Int], heights: [CGFloat], from base: Columns, sizes: [CardSize]
    ) -> CGFloat {
        var tops = base.tops
        var room = base.tails.map { $0.reduce(0) { $0 + $1.room } }
        var soft = base.tails.map { $0.contains { !$0.firm } }
        for (k, c) in deal.enumerated() {
            tops[c] += heights[k] + spacing
            room[c] += heights[k] * sizes[run[k]].stretch
            soft[c] = soft[c] || !sizes[run[k]].firm
        }
        return cost(tops: tops, room: room, soft: soft)
    }

    // level grows the cards so every column ends at foot: wide cards that end
    // two columns grow first, then each column grows its cards, those that
    // scale first.
    private func level(_ cols: inout Columns, foot: CGFloat, sizes: [CardSize], out: inout [CGRect]) {
        let n = cols.tops.count
        for c in 0..<max(0, n - 1) {
            guard let card = cols.wideEnds[c], cols.wideEnds[c + 1] == card else { continue }
            let add = min(foot - cols.tops[c], foot - cols.tops[c + 1], out[card].height * sizes[card].stretch)
            guard add > 0 else { continue }
            out[card].size.height += add
            cols.tops[c] += add
            cols.tops[c + 1] += add
        }
        for c in 0..<n {
            let gap = foot - cols.tops[c]
            let used = grow(&cols.tails[c], by: gap, frames: &out)
            spread(&cols.tails[c], by: gap - used, frames: &out)
            cols.tops[c] = max(cols.tops[c], foot)
        }
    }

    // flushPair finds the highest pair of neighbor columns a wide card can sit
    // across without leaving a hole: both end level, or the cards above the
    // lower one can grow to meet the other.
    private func flushPair(_ cols: Columns) -> (column: Int, y: CGFloat, low: Int, hole: CGFloat)? {
        let tops = cols.tops
        var pick: (column: Int, y: CGFloat, low: Int, hole: CGFloat)?
        for c in 0..<(tops.count - 1) {
            let y = max(tops[c], tops[c + 1])
            let low = tops[c] < tops[c + 1] ? c : c + 1
            let hole = y - tops[low]
            if hole > 0.5, hole > cols.tails[low].reduce(0, { $0 + $1.room }) { continue }
            if pick == nil || y < pick!.y - 0.5 {
                pick = (c, y, low, hole)
            }
        }
        return pick
    }

    // grow shares amount among a column's cards by how much each may gain,
    // moving each later card down by what the cards above it gained, and
    // returns what it used.
    @discardableResult
    private func grow(_ tail: inout [Placed], by amount: CGFloat, frames: inout [CGRect]) -> CGFloat {
        let room = tail.reduce(0) { $0 + $1.room }
        guard amount > 0.5, room > 0 else { return 0 }
        let share = min(1, amount / room)
        var shift: CGFloat = 0
        for k in tail.indices {
            let gain = tail[k].room * share
            frames[tail[k].card].origin.y += shift
            frames[tail[k].card].size.height += gain
            tail[k].room -= gain
            shift += gain
        }
        return shift
    }

    // spread shares amount among a column's cards by their heights, so the
    // column ends at the foot, moving each later card down by what the cards
    // above it gained. Firm cards gain nothing while the column holds a card
    // that is not firm.
    private func spread(_ tail: inout [Placed], by amount: CGFloat, frames: inout [CGRect]) {
        let soft = tail.contains { !$0.firm }
        let weight = { (p: Placed) in soft && p.firm ? 0 : p.height }
        let total = tail.reduce(0) { $0 + weight($1) }
        guard amount > 0.5, total > 0 else { return }
        var shift: CGFloat = 0
        for k in tail.indices {
            let gain = amount * weight(tail[k]) / total
            frames[tail[k].card].origin.y += shift
            frames[tail[k].card].size.height += gain
            shift += gain
        }
    }

    // elastic is the radar's height: the natural height of the card that
    // lands beside it, held between a square and a wide letterbox.
    private func elastic(width: CGFloat, beside next: Int?, colW: CGFloat, measure: Measure) -> CGFloat {
        let low = max(radarMin, width / 2.2)
        guard let next else { return min(max(width * 0.6, low), max(low, 460)) }
        return min(max(measure(next, colW, nil), low), max(low, width))
    }
}
