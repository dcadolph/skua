import AppIntents
import SwiftUI
import WidgetKit

// PhoneDesignEntity is a design as a phone widget's editor lists it: one made
// in the complication builder, or a ready-made one.
struct PhoneDesignEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Design"
    static let defaultQuery = PhoneDesignQuery()

    // id is the design's stable key.
    let id: String
    // name is the design's name.
    let name: String
    // about says what kind of design it is.
    let about: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(about)")
    }

    // init wraps a design.
    init(_ d: SavedDesign) {
        id = d.id
        name = d.name
        about = d.isPreset ? d.design.template.title : "Yours, \(d.design.template.title.lowercased())"
    }
}

// PhoneDesignQuery finds designs by id for the widget editor.
struct PhoneDesignQuery: EntityQuery {
    // entities returns the designs still known for the ids.
    func entities(for identifiers: [String]) async throws -> [PhoneDesignEntity] {
        let all = DesignStore.saved() + DesignPresets.all
        return identifiers.compactMap { id in all.first { $0.id == id }.map(PhoneDesignEntity.init) }
    }

    // suggestedEntities lists every design.
    func suggestedEntities() async throws -> [PhoneDesignEntity] {
        (DesignStore.saved() + DesignPresets.all).map(PhoneDesignEntity.init)
    }
}

// PhoneDesignOptions builds a shape's design list: the person's own designs,
// then the ready-made ones, each under its own heading.
enum PhoneDesignOptions {
    // collection is the list for a shape.
    static func collection(_ shape: PhoneDesignShape) -> IntentItemCollection<PhoneDesignEntity> {
        let own = PhoneDesigns.own(shape, saved: DesignStore.saved()).map { IntentItem(PhoneDesignEntity($0)) }
        let ready = PhoneDesigns.ready(shape).map { IntentItem(PhoneDesignEntity($0)) }
        var sections: [IntentItemSection<PhoneDesignEntity>] = []
        if !own.isEmpty { sections.append(IntentItemSection("Your designs", items: own)) }
        sections.append(IntentItemSection("Ready-made", items: ready))
        return IntentItemCollection(sections: sections)
    }
}

// RingsOptions lists the designs the rings widget can draw.
struct RingsOptions: DynamicOptionsProvider {
    // results are the round designs and corner gauges.
    func results() async throws -> IntentItemCollection<PhoneDesignEntity> { PhoneDesignOptions.collection(.rings) }
}

// GaugesOptions lists the designs the gauges widget can draw.
struct GaugesOptions: DynamicOptionsProvider {
    // results are the rectangular designs.
    func results() async throws -> IntentItemCollection<PhoneDesignEntity> { PhoneDesignOptions.collection(.gauges) }
}

// LineOptions lists the designs the line widget can draw.
struct LineOptions: DynamicOptionsProvider {
    // results are the inline designs.
    func results() async throws -> IntentItemCollection<PhoneDesignEntity> { PhoneDesignOptions.collection(.line) }
}

// PhoneDesignIntent is what the person picks for a design widget.
protocol PhoneDesignIntent: WidgetConfigurationIntent {
    // shape is the widget the intent configures.
    static var shape: PhoneDesignShape { get }
    // design is the design picked, nil for the shape's starting design.
    var design: PhoneDesignEntity? { get }
    // place is the place picked, nil for the phone's own location.
    var place: WidgetPlaceEntity? { get }
    // palette is the palette the widget draws in.
    var palette: PaletteChoice { get }
    init()
}

// RingsIntent configures the rings widget.
struct RingsIntent: PhoneDesignIntent {
    static let title: LocalizedStringResource = "Skua rings"
    static let description = IntentDescription("Pick a design from the complication builder, and a place.")
    static let shape = PhoneDesignShape.rings

    // design is the design drawn.
    @Parameter(title: "Design", optionsProvider: RingsOptions())
    var design: PhoneDesignEntity?

    // place is where the forecast is for.
    @Parameter(title: "Place")
    var place: WidgetPlaceEntity?

    // palette is the palette the widget draws in.
    @Parameter(title: "Palette", default: .match)
    var palette: PaletteChoice

    init() {}
}

// GaugesIntent configures the gauges widget.
struct GaugesIntent: PhoneDesignIntent {
    static let title: LocalizedStringResource = "Skua gauges"
    static let description = IntentDescription("Pick a design from the complication builder, and a place.")
    static let shape = PhoneDesignShape.gauges

    // design is the design drawn.
    @Parameter(title: "Design", optionsProvider: GaugesOptions())
    var design: PhoneDesignEntity?

    // place is where the forecast is for.
    @Parameter(title: "Place")
    var place: WidgetPlaceEntity?

    // palette is the palette the widget draws in.
    @Parameter(title: "Palette", default: .match)
    var palette: PaletteChoice

    init() {}
}

// LineIntent configures the line widget.
struct LineIntent: PhoneDesignIntent {
    static let title: LocalizedStringResource = "Skua line"
    static let description = IntentDescription("Pick a design from the complication builder, and a place.")
    static let shape = PhoneDesignShape.line

    // design is the design drawn.
    @Parameter(title: "Design", optionsProvider: LineOptions())
    var design: PhoneDesignEntity?

    // place is where the forecast is for.
    @Parameter(title: "Place")
    var place: WidgetPlaceEntity?

    // palette is the palette the widget draws in.
    @Parameter(title: "Palette", default: .match)
    var palette: PaletteChoice

    init() {}
}

// PhoneDesignEntry is one moment of a design widget.
struct PhoneDesignEntry: TimelineEntry {
    // date is when the entry shows.
    let date: Date
    // design is the design drawn.
    let design: SavedDesign
    // spot is the place and its forecast.
    let spot: WidgetSpot
    // palette is the palette the widget draws in.
    var palette: Palette = Theme.active
}

// PhoneDesignProvider builds a design widget's timeline from one forecast
// fetch, each entry reading it at its own time.
struct PhoneDesignProvider<I: PhoneDesignIntent>: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PhoneDesignEntry {
        PhoneDesignEntry(date: Date(), design: PhoneDesigns.resolve(nil, shape: I.shape, saved: []),
                         spot: WidgetSpot(name: "Skua", here: true, lat: 0, lon: 0, forecast: nil))
    }

    func snapshot(for configuration: I, in context: Context) async -> PhoneDesignEntry {
        Theme.reload()
        let d = design(configuration)
        let spot = await WidgetSpot.load(configuration.place?.choice ?? .here, extras: PhoneDesigns.needsExtras(d.design))
        return PhoneDesignEntry(date: Date(), design: d, spot: spot, palette: configuration.palette.palette)
    }

    func timeline(for configuration: I, in context: Context) async -> Timeline<PhoneDesignEntry> {
        Theme.reload()
        let d = design(configuration)
        let spot = await WidgetSpot.load(configuration.place?.choice ?? .here, extras: PhoneDesigns.needsExtras(d.design))
        let now = Date()
        let dates = PhoneTimeline.dates(now: now, fiveMinute: d.design.countsDown && spot.forecast != nil)
        let palette = configuration.palette.palette
        return Timeline(entries: dates.map { PhoneDesignEntry(date: $0, design: d, spot: spot, palette: palette) },
                        policy: .after(PhoneTimeline.reload(spot.forecast, now: now)))
    }

    // design is the design a configuration draws.
    private func design(_ c: I) -> SavedDesign {
        PhoneDesigns.resolve(c.design?.id, shape: I.shape, saved: DesignStore.saved())
    }
}

// PhoneDesignWidget is a design widget for one shape.
struct PhoneDesignWidget<I: PhoneDesignIntent>: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: I.shape.kind, intent: I.self, provider: PhoneDesignProvider<I>()) { entry in
            PhoneDesignView(entry: entry)
                .environment(\.palette, entry.palette)
        }
        .configurationDisplayName(Self.name)
        .description(Self.about)
        .supportedFamilies(Self.families)
    }

    // name is the widget's name in the gallery.
    private static var name: String {
        switch I.shape {
        case .rings: "Skua rings"
        case .gauges: "Skua gauges"
        case .line: "Skua line"
        }
    }

    // about is the gallery's description.
    private static var about: String {
        switch I.shape {
        case .rings: "Your round designs from the complication builder, or a ready-made one."
        case .gauges: "Your gauge designs from the complication builder, or a ready-made one."
        case .line: "Two values beside the Lock Screen clock."
        }
    }

    // families are the slots the shape fits.
    private static var families: [WidgetFamily] {
        #if os(iOS)
        switch I.shape {
        case .rings: [.accessoryCircular, .systemSmall, .systemMedium]
        case .gauges: [.accessoryRectangular, .systemMedium]
        case .line: [.accessoryInline]
        }
        #else
        switch I.shape {
        case .rings: [.systemSmall, .systemMedium]
        case .gauges: [.systemMedium]
        case .line: []
        }
        #endif
    }
}

// PhoneDesignView draws an entry in the widget's slot and look, and opens
// Skua on the widget's place when tapped.
struct PhoneDesignView: View {
    // entry is the moment drawn.
    let entry: PhoneDesignEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let _ = PlaceClock.zone = entry.spot.zone
        DesignWidgetFace(design: entry.design, fc: entry.spot.forecast, place: entry.spot.name,
                         here: entry.spot.here, date: entry.date, size: PhoneWidgetSize(family),
                         look: GaugeLook.widget(mode), hasPlace: entry.spot.hasPlace)
            .widgetURL(entry.spot.link)
            .skuaBackground(family)
    }
}

extension GaugeLook {
    // widget is the look for a widget's rendering mode.
    static func widget(_ mode: WidgetRenderingMode) -> GaugeLook {
        switch mode {
        case .vibrant: .vibrantLook
        case .accented: GaugeLook(accented: true)
        default: .full
        }
    }
}

extension PhoneWidgetSize {
    // init maps a widget family to its slot.
    init(_ family: WidgetFamily) {
        switch family {
        #if os(iOS)
        case .accessoryCircular: self = .circular
        case .accessoryRectangular: self = .rectangular
        case .accessoryInline: self = .inline
        #endif
        case .systemSmall: self = .small
        case .systemLarge: self = .large
        case .systemExtraLarge: self = .extraLarge
        default:
            if #available(iOS 27, macOS 27, *), family == .systemExtraLargePortrait {
                self = .extraLargePortrait
            } else {
                self = .medium
            }
        }
    }
}
