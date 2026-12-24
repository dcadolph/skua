import SwiftUI

// FlightTile is one thing on the flight plan: a weather moment, or one of your own
// plans graded against the forecast. Plans are personal, so they lead.
enum FlightTile: Identifiable {
    case moment(Waypoint)
    case plan(Plan, PlanVerdict)
    case event(CalEvent, PlanVerdict)

    var id: String {
        switch self {
        case .moment(let w): return "m-" + w.id
        case .plan(let p, _): return "p-\(p.id)"
        case .event(let e, _): return "e-\(e.id)"
        }
    }
    // at orders the tiles on the timeline.
    var at: Date {
        switch self {
        case .moment(let w): return w.at
        case .plan(let p, _): return p.start
        case .event(let e, _): return e.start
        }
    }
}

// FlightLayout is how Flight Plan arranges itself for a text size.
enum FlightLayout {
    // across is three tiles side by side.
    case across
    // rows is one full width row per tile.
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
}

// MarkedWords sets a mark beside its words, or above them at the accessibility
// text sizes.
struct MarkedWords<Mark: View, Words: View>: View {
    // spacing is the gap when they sit side by side.
    var spacing: CGFloat = 10
    // alignment lines the two up when they sit side by side.
    var alignment: VerticalAlignment = .top
    @ViewBuilder let mark: Mark
    @ViewBuilder let words: Words
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = FlightLayout(textSize) == .stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout {
            mark
            words
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// FlightPlanCard reads the day as a plan, not a forecast: a plain-language read of
// the arc, then the few things worth planning around, your own plans first, graded
// against the weather, then the weather moments. Tapping any of them opens detail.
struct FlightPlanCard: View {
    let forecast: Forecast
    // lightning folds a storm into the read and the moments when risk is on the board.
    var lightning: Lightning? = nil
    // plans are your upcoming plans, graded and surfaced ahead of the weather.
    var plans: [Plan] = []
    // events are your upcoming calendar events, graded like plans.
    var events: [CalEvent] = []
    // notes are Bonxie's wildlife notes for outdoor events and plans, keyed
    // by tile id.
    var notes: [String: [FieldNote]] = [:]
    // placeName names the shown place, where the notes' reports come from.
    var placeName = ""
    // selected is the tile opened into a detail sheet.
    @State private var selected: FlightTile?
    @Environment(\.dynamicTypeSize) private var textSize

    // tiles weaves what is yours (plans, then calendar events) first, graded against
    // the weather, then fills with the top weather moments, capped and time sorted.
    private var tiles: [FlightTile] {
        let now = Date()
        let soon = now.addingTimeInterval(20 * 3600)
        let planTiles: [FlightTile] = plans
            .filter { $0.start > now && $0.start < soon }
            .compactMap { p in
                gradeWindow(forecast, start: p.start, end: p.end, kind: p.kind).map { .plan(p, $0) }
            }
        let eventTiles: [FlightTile] = events
            .filter { $0.start > now && $0.start < soon }
            .compactMap { e in
                gradeEvent(forecast, event: e).map { .event(e, $0) }
            }
        let personal = (planTiles + eventTiles).sorted { $0.at < $1.at }
        let shownPersonal = Array(personal.prefix(3))
        let need = max(0, 3 - shownPersonal.count)
        let moments = FlightPlan.keyMoments(for: forecast, lightning: lightning)
            .prefix(need).map { FlightTile.moment($0) }
        return (shownPersonal + moments).sorted { $0.at < $1.at }
    }

    var body: some View {
        GlassSection(title: "Flight plan", icon: "paperplane.fill", tint: Theme.cyan) {
            Text(FlightPlan.summary(for: forecast, lightning: lightning))
                .typeFont(size: 21, relativeTo: .title3, weight: .regular, design: .serif)
                .foregroundStyle(Theme.text)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            let all = tiles
            if !all.isEmpty {
                let layout = FlightLayout(textSize) == .across
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
                layout {
                    ForEach(all) { t in
                        let words = words(for: t)
                        Button {
                            selected = t
                            Haptics.tick()
                        } label: {
                            tile(words)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(words.spoken)
                    }
                }
                .padding(.top, 16)
            }
            CalendarAsk()
            WeekAhead(forecast: forecast)
        }
        .onAppear { if shotSheet == "moment" { selected = tiles.first } }
        .sheet(item: $selected) { sheet($0).holdsAlerts() }
    }

    // sheet is the detail behind a tile.
    @ViewBuilder
    private func sheet(_ t: FlightTile) -> some View {
        switch t {
        case .moment(let w):
            FlightMomentSheet(moment: w, forecast: forecast)
        case .plan(let p, let v):
            PlanMomentSheet(plan: p, verdict: v, forecast: forecast, notes: notes[t.id] ?? [], placeName: placeName)
        case .event(let e, let v):
            EventMomentSheet(event: e, verdict: v, forecast: forecast, notes: notes[t.id] ?? [], placeName: placeName)
        }
    }

    // TileWords is what one tile shows.
    private struct TileWords {
        // icon is the tile's symbol.
        let icon: String
        // tint colors the symbol.
        let tint: Color
        // label names the tile.
        let label: String
        // at is the time, or the words that stand in for one.
        let at: String
        // sub is the hint, empty for none.
        let sub: String
        // own is set when the label is a calendar event's own title, which can
        // run long.
        var own = false
        // spoken is the tile read as one line.
        var spoken: String { [label, at, sub].filter { !$0.isEmpty }.joined(separator: ", ") }
    }

    // words picks a tile's words: a plan or event graded by color, or a weather moment.
    private func words(for t: FlightTile) -> TileWords {
        switch t {
        case .plan(let p, let v):
            return TileWords(
                icon: p.kind.icon, tint: v.color, label: p.kind.label, at: p.start.startClock(), sub: planHint(p, v))
        case .event(let e, let v):
            return TileWords(
                icon: "calendar", tint: v.color, label: e.title, at: e.start.startClock(), sub: eventHint(e, v),
                own: true)
        case .moment(let w):
            let brief = FlightPlan.brief(for: w)
            return TileWords(
                icon: w.icon, tint: w.tint, label: brief.label,
                at: w.namesHour ? w.at.startClock(in: PlaceClock.zone) : w.title, sub: brief.sub)
        }
    }

    // tile renders one flight tile for the text size.
    private func tile(_ words: TileWords) -> some View {
        Group {
            switch FlightLayout(textSize) {
            case .across:
                narrowTile(words)
            case .rows:
                HStack(spacing: 12) {
                    symbol(words).grownWidth(28, relativeTo: .title3)
                    wideWords(words)
                    chevron
                }
            case .stacked:
                VStack(alignment: .leading, spacing: 8) {
                    symbol(words)
                    wideWords(words)
                }
            }
        }
        .padding(12)
        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // symbol is a tile's mark.
    private func symbol(_ words: TileWords) -> some View {
        Image(systemName: words.icon)
            .typeFont(size: 18, relativeTo: .title3, weight: .semibold)
            .foregroundStyle(words.tint)
    }

    // chevron hints that a tile opens.
    private var chevron: some View {
        Image(systemName: "chevron.forward")
            .typeFont(size: 9, relativeTo: .caption, weight: .semibold)
            .foregroundStyle(Theme.muted.opacity(0.4))
    }

    // wideWords is a full width tile's words at full size. Only an event's own
    // title is cut, since its sheet has it whole.
    private func wideWords(_ words: TileWords) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(words.label.uppercased())
                .typeFont(size: 10, relativeTo: .caption, weight: .semibold)
                .kerning(0.6)
                .foregroundStyle(Theme.muted)
                .lineLimit(words.own ? 2 : nil)
            Text(words.at)
                .typeFont(size: 18, relativeTo: .title3, weight: .semibold, design: .serif)
                .foregroundStyle(Theme.text)
            if !words.sub.isEmpty {
                Text(words.sub)
                    .typeFont(size: 11.5, relativeTo: .caption)
                    .foregroundStyle(Theme.muted)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // narrowTile is one of three tiles across, a fixed height so they match.
    private func narrowTile(_ words: TileWords) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                symbol(words)
                Spacer(minLength: 0)
                chevron
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(words.label.uppercased())
                    .typeFont(size: 10, weight: .semibold)
                    .kerning(0.6)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                Text(words.at)
                    .typeFont(size: 18, weight: .semibold, design: .serif)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !words.sub.isEmpty {
                Text(words.sub)
                    .typeFont(size: 11.5)
                    .foregroundStyle(Theme.muted)
                    // A single long word shrinks to fit, since a second line would split it.
                    .lineLimit(words.sub.contains(" ") ? 2 : 1)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 110, maxHeight: 110, alignment: .topLeading)
    }

    // planHint is the tile read for a graded plan, which you can move.
    private func planHint(_ p: Plan, _ v: PlanVerdict) -> String {
        if let hint = hazardHint(v) { return hint }
        switch v.grade {
        case "Good": return v.hazard == "showers" ? "showers possible" : dryHint(windowHours(forecast, start: p.start, end: p.end))
        case "Fair": return "doable, barely"
        default: return "rough — move it"
        }
    }

    // eventHint is the tile read for a graded calendar event, which usually cannot
    // move, so it braces for the weather rather than rescheduling.
    private func eventHint(_ e: CalEvent, _ v: PlanVerdict) -> String {
        if let hint = hazardHint(v) { return hint }
        switch v.grade {
        case "Good": return v.hazard == "showers" ? "chance of showers" : dryHint(windowHours(forecast, start: e.start, end: e.end))
        case "Fair": return "dress right"
        default: return "brace for it"
        }
    }
}

// fallsIcon marks the falling weather a chance is for.
func fallsIcon(_ falls: String) -> String {
    switch falls {
    case "rain": "drop.fill"
    case "thunder": "cloud.bolt.fill"
    default: "snowflake"
    }
}

// hazardHint is the tile read for storms, downpours, snow, sleet, and ice, the
// same for plans and events, nil for any other hazard.
func hazardHint(_ v: PlanVerdict) -> String? {
    HourKind(rawValue: v.hazard).map { Falling($0).hint(rough: v.grade == "Rough") }
}

// dryHint names the sky over a dry window by its average cloud, so a gray
// afternoon never reads as clear. With no cloud reading it says only that it is dry.
func dryHint(_ hours: [HourlyPoint]) -> String {
    if hours.contains(where: \.isFoggy) { return "dry, foggy" }
    let cover = hours.compactMap(\.cloudCover)
    guard !cover.isEmpty else { return "dry" }
    switch cover.reduce(0, +) / cover.count {
    case ...20: return "clear skies"
    case ...70: return "dry, some cloud"
    default: return "dry, full cloud"
    }
}

// FlightMomentSheet is the detail behind a tapped weather moment: the skua's deeper
// read, the shape of the hours around it, and a one-tap reminder.
struct FlightMomentSheet: View {
    let moment: Waypoint
    let forecast: Forecast
    @Environment(\.dismiss) private var dismiss
    @State private var reminded = false

    private var window: [HourlyPoint] {
        forecast.hourly.filter {
            $0.time >= moment.at.addingTimeInterval(-2 * 3600)
                && $0.time <= moment.at.addingTimeInterval(3 * 3600)
        }
    }

    var body: some View {
        MomentDetailScaffold(dismiss: dismiss) {
            DetailHeader(icon: moment.icon, tint: moment.tint, title: moment.title,
                         when: moment.namesHour
                             ? "\(moment.at.placeTime) · \(FlightPlan.countdown(to: moment.at))" : moment.detail ?? "")
            BirdRead(text: FlightPlan.take(for: moment))
            if !window.isEmpty { HourWindow(hours: window, daily: forecast.daily) }
            if moment.namesHour, moment.at > Date() {
                RemindButton(at: moment.at, title: moment.title, message: FlightPlan.take(for: moment), reminded: $reminded)
            }
        }
    }
}

// PlanMomentSheet is the detail behind a tapped plan: the bird's verdict, a better
// time if one exists, any wildlife note for it, the hours of your window, and a
// reminder.
struct PlanMomentSheet: View {
    let plan: Plan
    let verdict: PlanVerdict
    let forecast: Forecast
    // notes are Bonxie's wildlife notes for the plan, empty for none.
    var notes: [FieldNote] = []
    // placeName names the place the notes' reports come from.
    var placeName = ""
    @Environment(\.dismiss) private var dismiss
    @State private var reminded = false

    private var window: [HourlyPoint] {
        windowHours(forecast, start: plan.start, end: plan.end)
    }
    private var suggestion: ShiftSuggestion? { bestShift(forecast, plan: plan) }

    var body: some View {
        MomentDetailScaffold(dismiss: dismiss) {
            DetailHeader(icon: plan.kind.icon, tint: verdict.color, title: plan.title,
                         when: "\(plan.whenText) · \(FlightPlan.countdown(to: plan.start))")
            VerdictBlock(verdict: verdict)
            // A better nearby time, when one clearly beats the choice.
            if let s = suggestion {
                MarkedWords {
                    Image(systemName: "arrow.uturn.forward.circle.fill").typeFont(size: 15, relativeTo: .callout).foregroundStyle(s.color)
                } words: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("A better window").typeFont(size: 11, relativeTo: .caption, weight: .semibold).kerning(0.5).foregroundStyle(Theme.muted)
                        Text(s.line).typeFont(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
                .background { TintedTile(tint: s.color) }
            }
            if !notes.isEmpty { OutingNotes(notes: notes, placeName: placeName) }
            if !window.isEmpty { HourWindow(hours: window, daily: forecast.daily) }
            if plan.start > Date() {
                RemindButton(at: plan.start, title: plan.title, message: verdict.line, reminded: $reminded)
            }
        }
    }
}

// EventMomentSheet is the detail behind a tapped calendar event: the bird's verdict
// on its weather, any wildlife note for it, the hours it covers, and a link to
// the calendar.
struct EventMomentSheet: View {
    let event: CalEvent
    let verdict: PlanVerdict
    let forecast: Forecast
    // notes are Bonxie's wildlife notes for the event, empty for none.
    var notes: [FieldNote] = []
    // placeName names the place the notes' reports come from.
    var placeName = ""
    @Environment(\.dismiss) private var dismiss

    private var window: [HourlyPoint] {
        windowHours(forecast, start: event.start, end: event.end)
    }
    private var when: String {
        var s = "\(event.start.formatted(date: .omitted, time: .shortened)) · \(FlightPlan.countdown(to: event.start))"
        if let loc = event.location, !loc.isEmpty { s += " · \(loc)" }
        return s
    }

    var body: some View {
        MomentDetailScaffold(dismiss: dismiss) {
            DetailHeader(icon: "calendar", tint: verdict.color, title: event.title, when: when)
            VerdictBlock(verdict: verdict)
            if !notes.isEmpty { OutingNotes(notes: notes, placeName: placeName) }
            if !window.isEmpty { HourWindow(hours: window, daily: forecast.daily) }
            OpenCalendarButton(at: event.start)
        }
    }
}

// OutingNotes is Bonxie's wildlife notes for an outdoor event or plan. The
// reports behind them are from near the shown place, which may not be where
// the event happens, so the block names that place.
struct OutingNotes: View {
    let notes: [FieldNote]
    // placeName names the place the reports come from.
    let placeName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("While you're out").typeFont(size: 12, relativeTo: .footnote, weight: .semibold).kerning(0.6).foregroundStyle(Theme.muted)
            ForEach(notes, id: \.self) { n in
                MarkedWords {
                    Image(systemName: "binoculars.fill").typeFont(size: 14, relativeTo: .footnote).foregroundStyle(Theme.green)
                } words: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(n.title).typeFont(.subheadline, weight: .semibold).foregroundStyle(Theme.green)
                        Text(n.text).typeFont(.body, design: .serif)
                            .foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text(placeName.isEmpty
                ? "From wildlife people reported near the place on screen."
                : "From wildlife people reported near \(placeName).")
                .typeFont(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// SheetButtonFace is the look of a sheet's full width button: a capsule, or a
// rounded rectangle at the accessibility text sizes, where a capsule's ends
// would cover the outer lines of a tall label.
private struct SheetButtonFace: ViewModifier {
    // ink colors the label.
    let ink: Color
    // fill colors the button.
    let fill: Color
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        let layout = FlightLayout(textSize)
        let shape = layout == .stacked
            ? AnyShape(RoundedRectangle(cornerRadius: 22, style: .continuous)) : AnyShape(Capsule())
        content
            .typeFont(size: 15, relativeTo: .callout, weight: .semibold)
            .foregroundStyle(ink)
            .padding(.horizontal, layout == .across ? 0 : 16)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(fill, in: shape)
    }
}

// OpenCalendarButton opens the Calendar app, on the event's day on iPhone. A
// calendar event already carries its own alerts, so a second reminder is redundant.
struct OpenCalendarButton: View {
    let at: Date
    @Environment(\.openURL) private var openURL

    // link opens Calendar. The Mac has no app for the iPhone's calshow link, and
    // its own link takes no day.
    private var link: URL? {
        #if os(macOS)
        URL(string: "ical://")
        #else
        URL(string: "calshow:\(at.timeIntervalSinceReferenceDate)")
        #endif
    }

    var body: some View {
        Button {
            if let link { openURL(link) }
            Haptics.tick()
        } label: {
            Label("Open in Calendar", systemImage: "calendar")
                .modifier(SheetButtonFace(ink: .black, fill: Theme.accent))
        }
        .buttonStyle(.plain)
    }
}

// VerdictBlock shows a graded window: the grade badge, its range, and the bird's call.
struct VerdictBlock: View {
    let verdict: PlanVerdict
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if FlightLayout(textSize) == .across {
                HStack(spacing: 8) { figures }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { figures }
                    VStack(alignment: .leading, spacing: 6) {
                        grade
                        temperatures
                        if verdict.chance >= 20 { chance(lead: "") }
                    }
                }
            }
            MarkedWords {
                Image(systemName: "bird.fill").typeFont(size: 14, relativeTo: .footnote).foregroundStyle(Theme.accent)
            } words: {
                Text(verdict.line).typeFont(.body, design: .serif)
                    .foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // figures is the grade, the temperatures, and any chance of rain or snow on
    // one line.
    @ViewBuilder
    private var figures: some View {
        grade
        temperatures
        if verdict.chance >= 20 { chance(lead: "· ") }
    }

    // grade is the grade's badge.
    private var grade: some View {
        Text(verdict.grade.uppercased())
            .typeFont(size: 11, relativeTo: .caption, weight: .bold).kerning(0.5)
            .foregroundStyle(Color.black)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(verdict.color, in: Capsule())
    }

    // temperatures is the window's range.
    private var temperatures: some View {
        Text(tempRange(verdict.lo, verdict.hi, joint: "–"))
            .typeFont(size: 13, relativeTo: .footnote, weight: .semibold, design: .serif).foregroundStyle(Theme.text)
    }

    // chance is the chance of rain or snow, after lead.
    private func chance(lead: String) -> some View {
        Text("\(lead)\(verdict.chance)% \(verdict.falls)")
            .typeFont(size: 12, relativeTo: .footnote).foregroundStyle(Theme.rain)
    }
}

// MomentDetailScaffold is the shared sheet chrome for a moment or plan detail.
struct MomentDetailScaffold<Content: View>: View {
    let dismiss: DismissAction
    @ViewBuilder let content: Content

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) { content }
                    .padding(20)
            }
            .background(Theme.page)
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(Theme.pageScheme)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// DetailHeader restates a moment or plan: mark, title, and when.
struct DetailHeader: View {
    let icon: String
    let tint: Color
    let title: String
    let when: String
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let side = grownSize(54, relativeTo: .title3, at: textSize)
        MarkedWords(spacing: 14, alignment: .center) {
            Image(systemName: icon)
                .typeFont(size: 26, relativeTo: .title3, weight: .semibold)
                .foregroundStyle(tint)
                .frame(width: side, height: side)
                .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        } words: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).typeFont(.title3, design: .serif).foregroundStyle(Theme.pageText)
                Text(when).typeFont(.subheadline).foregroundStyle(Theme.pageMuted)
            }
        }
    }
}

// BirdRead is the skua's plain read block.
struct BirdRead: View {
    let text: String
    var body: some View {
        MarkedWords {
            Image(systemName: "bird.fill").typeFont(size: 14, relativeTo: .footnote).foregroundStyle(Theme.accent)
        } words: {
            Text(text).typeFont(.body, design: .serif).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// HourWindow lays out the hours of a window so it has a shape.
struct HourWindow: View {
    let hours: [HourlyPoint]
    // daily supplies sunrise and sunset for the night icons.
    var daily: [DailyPoint] = []
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("The window").typeFont(size: 12, relativeTo: .footnote, weight: .semibold).kerning(0.6).foregroundStyle(Theme.muted)
            ForEach(hours) { h in
                hourLine(h)
            }
        }
        .padding(Theme.isLight ? 14 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Theme.isLight ? Theme.elevated : Color.clear,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // hourLine is one hour. Above the default text size the condition moves to
    // a second line where it does not fit on the first.
    @ViewBuilder
    private func hourLine(_ h: HourlyPoint) -> some View {
        switch FlightLayout(textSize) {
        case .across:
            HStack(spacing: 12) {
                columns(h)
                condition(h).lineLimit(1)
                Spacer(minLength: 0)
                chance(h)
            }
        case .rows:
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    columns(h)
                    condition(h)
                    Spacer(minLength: 0)
                    chance(h)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 12) { columns(h) }
                    secondLine(h)
                }
            }
        case .stacked:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 12) {
                    time(h)
                    symbol(h)
                    temperature(h)
                }
                secondLine(h)
            }
        }
    }

    // columns is the hour's time, symbol, and temperature in lined up columns.
    @ViewBuilder
    private func columns(_ h: HourlyPoint) -> some View {
        time(h).grownWidth(54, relativeTo: .footnote, alignment: .leading)
        symbol(h).grownWidth(22, relativeTo: .callout)
        temperature(h).grownWidth(42, relativeTo: .callout, alignment: .leading)
    }

    // secondLine is the condition and chance under the rest of the hour, one
    // above the other where a long word would split beside the chance.
    private func secondLine(_ h: HourlyPoint) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                condition(h)
                Spacer(minLength: 0)
                chance(h)
            }
            VStack(alignment: .leading, spacing: 2) {
                condition(h).fixedSize(horizontal: false, vertical: true)
                chance(h)
            }
        }
    }

    // time names the hour.
    private func time(_ h: HourlyPoint) -> some View {
        Text(h.time.placeHour)
            .typeFont(size: 13, relativeTo: .footnote, weight: .medium, design: .monospaced)
            .foregroundStyle(Theme.muted)
    }

    // symbol is the hour's sky.
    private func symbol(_ h: HourlyPoint) -> some View {
        Image(systemName: conditionSymbol(h.condition, night: isNight(h.time, daily: daily)))
            .typeFont(size: 15, relativeTo: .callout).symbolRenderingMode(.multicolor)
    }

    // temperature is the hour's temperature.
    private func temperature(_ h: HourlyPoint) -> some View {
        Text("\(f(h.tempC))°").typeFont(size: 15, relativeTo: .callout, weight: .semibold, design: .serif)
            .foregroundStyle(Theme.text)
    }

    // condition is the hour's weather in words.
    private func condition(_ h: HourlyPoint) -> some View {
        Text(h.condition).typeFont(size: 13, relativeTo: .footnote).foregroundStyle(Theme.muted)
    }

    // chance is the hour's chance of rain or snow, when it is worth naming.
    @ViewBuilder
    private func chance(_ h: HourlyPoint) -> some View {
        if h.precipProb >= 20 {
            Text("\(h.precipProb)%").typeFont(size: 12, relativeTo: .footnote, weight: .semibold)
                .foregroundStyle(Theme.rain).fixedSize()
        }
    }
}

// TintedTile is the backing of a block washed in its tint. On a light page
// an ink tile sits under the wash, so the block's text and data colors stay on
// dark.
struct TintedTile: View {
    // tint is the block's color.
    let tint: Color

    var body: some View {
        ZStack {
            if Theme.isLight {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.elevated)
            }
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tint.opacity(0.12))
        }
    }
}

// RemindButton schedules a one-off notification for a moment or plan.
struct RemindButton: View {
    let at: Date
    let title: String
    let message: String
    // lead is how far before `at` the reminder fires, in seconds. Zero fires at
    // the time itself; an appointment wants a head start.
    var lead: TimeInterval = 0
    @Binding var reminded: Bool

    var body: some View {
        Button {
            Notifier.scheduleReminder(at: at.addingTimeInterval(-lead), title: title, body: message)
            Haptics.tick()
            withAnimation(.snappy) { reminded = true }
        } label: {
            Label(
                reminded ? "Reminder set" : remindLabel,
                systemImage: reminded ? "checkmark.circle.fill" : "bell.fill")
                .modifier(SheetButtonFace(
                    ink: reminded ? Theme.green : .black, fill: reminded ? Theme.elevated : Theme.accent))
        }
        .buttonStyle(.plain)
        .disabled(reminded)
    }

    // remindLabel names the button by when it will fire: a lead time reads as
    // minutes before, otherwise the exact time.
    private var remindLabel: String {
        if lead >= 60 {
            return "Remind me \(Int(lead / 60)) min before"
        }
        return "Remind me at \(at.formatted(date: .omitted, time: .shortened))"
    }
}
