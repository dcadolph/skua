import SwiftUI
import WidgetKit

#if DEBUG
// GalleryItem is one complication the gallery lays out.
struct GalleryItem {
    // key names it in launch arguments and file names.
    let key: String
    // name is its name in the picker.
    let name: String
    // families are its shapes.
    let families: [WidgetFamily]
    // view draws an entry.
    let view: (SkuaEntry) -> AnyView

    // of builds an item from a ready-made spec.
    static func of<S: ReadySpec>(_ key: String, _ spec: S.Type) -> GalleryItem {
        GalleryItem(key: key, name: S.name, families: S.families) { AnyView(S.view($0)) }
    }

    // items are the ready-made complications in picker order.
    static let items: [GalleryItem] = [
        .of("now", NowSpec.self), .of("rain", RainSpec.self), .of("tempchart", TempChartSpec.self),
        .of("rainchance", RainChanceSpec.self), .of("sun", SunSpec.self), .of("highlow", HighLowSpec.self),
        .of("feels", FeelsSpec.self), .of("uv", UVSpec.self), .of("wind", WindSpec.self),
        .of("humidity", HumiditySpec.self), .of("moon", MoonSpec.self), .of("best", BestSpec.self),
        .of("bonxie", BonxieSpec.self), .of("air", AirSpec.self),
        GalleryItem(key: "rainstack", name: "Rain soon (Smart Stack)", families: [.accessoryRectangular]) {
            AnyView(MetricView(entry: $0, metrics: [.rainNextHour], layout: .chart))
        },
    ]
}

// CaseSize is one Apple Watch case size's complication slots, from the
// Human Interface Guidelines' complication sizes. The guidelines give 45mm
// and 49mm the same sizes.
struct CaseSize {
    // name is the case size, e.g. "45mm".
    let name: String
    // circular is the circular slot's side.
    let circular: CGFloat
    // rect is the rectangular slot.
    let rect: CGSize

    // all are the sizes the gallery compares.
    static let all = [
        CaseSize(name: "41mm", circular: 44.5, rect: CGSize(width: 171.5, height: 73)),
        CaseSize(name: "45mm", circular: 50, rect: CGSize(width: 193, height: 82)),
        CaseSize(name: "49mm", circular: 50, rect: CGSize(width: 193, height: 82)),
    ]

    // large is the 45mm and 49mm size.
    static let large = all[1]

    // sheet is the size the sheets draw at, large unless a sweep picks
    // another.
    static var sheet = large

    // size is a family's slot.
    func size(_ fam: WidgetFamily) -> CGSize {
        switch fam {
        case .accessoryCircular: CGSize(width: circular, height: circular)
        case .accessoryCorner: CGSize(width: GalleryCorner<EmptyView>.tile, height: GalleryCorner<EmptyView>.tile)
        case .accessoryRectangular: rect
        default: CGSize(width: rect.width, height: 20)
        }
    }
}

// galleryTint is the tinted face's color the gallery shows, an orange face.
let galleryTint = Color(red: 1.0, green: 0.62, blue: 0.24)

// familyName names a family for the sheets.
func familyName(_ fam: WidgetFamily) -> String {
    switch fam {
    case .accessoryCircular: "Circular"
    case .accessoryCorner: "Corner"
    case .accessoryRectangular: "Rectangular"
    default: "Inline"
    }
}

// GalleryCell draws one complication in one family and look, at a case
// size, on a faint outline of its slot.
struct GalleryCell: View {
    // content is the complication.
    let content: AnyView
    // family is the shape.
    let family: WidgetFamily
    // tinted draws the tinted face's look.
    let tinted: Bool
    // size is the case size.
    var size = CaseSize.sheet
    // outlined draws the faint outline of the slot.
    var outlined = true

    var body: some View {
        let s = size.size(family)
        content
            .environment(\.forcedSlot, Slot(family: family, accented: tinted, galleryTint: galleryTint, gallery: true))
            .foregroundStyle(tinted ? Color.white.opacity(0.85) : Color.white)
            .frame(width: s.width, height: s.height, alignment: .leading)
            .background {
                if outlined && family != .accessoryCorner {
                    RoundedRectangle(cornerRadius: family == .accessoryCircular ? s.width / 2 : 8)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
                }
            }
    }
}

// Gallery lays out one complication in every family on screen, in full color
// or tinted with -SkuaWatchGalleryTint, for a simulator screenshot. With the
// key "sheets" it writes every contact sheet to the app's tmp folder.
struct Gallery: View {
    // stored is the cached forecast the complications read.
    let stored: WatchCache.Stored
    // key picks the complication, or "sheets".
    let key: String
    // written is how many sheets were written, nil until done.
    @State private var written: Int?

    var body: some View {
        let entry = SkuaEntry(date: Self.moment(stored), stored: stored)
        if key == "designs" {
            DesignsView()
        } else if key == "sheets" {
            Text(written.map { "Wrote \($0) sheets." } ?? "Writing sheets.")
                .task { written = GallerySheets.writeAll(entry) }
        } else {
            let item = GalleryItem.items.first { $0.key == key } ?? GalleryItem.items[0]
            let tinted = UserDefaults.standard.bool(forKey: "SkuaWatchGalleryTint")
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(item.families.filter { $0 == .accessoryCircular || $0 == .accessoryCorner }, id: \.self) { fam in
                            GalleryCell(content: item.view(entry), family: fam, tinted: tinted)
                        }
                    }
                    ForEach(item.families.filter { $0 == .accessoryRectangular || $0 == .accessoryInline }, id: \.self) { fam in
                        GalleryCell(content: item.view(entry), family: fam, tinted: tinted)
                    }
                }
            }
        }
    }
}

extension Gallery {
    // moment is the time the gallery draws at: now for a live forecast or a
    // replayed recording, and otherwise the recording's own moment, so every
    // clock time and the data's age read as they did when it was made.
    static func moment(_ stored: WatchCache.Stored) -> Date {
        WatchStore.isFixture && !FixtureReplay.isOn ? stored.forecast.current.time : Date()
    }
}

// GallerySheets renders contact sheets: each ready-made complication in each
// family, full color beside tinted; the custom complication's every metric in
// each family and layout; and the case sizes side by side.
@MainActor
enum GallerySheets {
    // out is where a sweep sends the sheets, nil for the app's tmp folder.
    static var out: URL?

    // dir is where the sheets go: the sweep's folder, else sheets in the
    // app's tmp folder.
    static var dir: URL {
        let d = out ?? FileManager.default.temporaryDirectory.appendingPathComponent("sheets")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    // writeAll renders every sheet and returns how many it wrote.
    static func writeAll(_ entry: SkuaEntry) -> Int {
        var n = 0
        for item in GalleryItem.items {
            n += write(itemSheet(item, entry), "w-\(item.key)")
        }
        for fam in allFamilies {
            n += write(metricSheet(fam, layout: .big, entry), "m-\(familyName(fam).lowercased())")
        }
        n += write(metricSheet(.accessoryRectangular, layout: .chart, entry), "m-rectangular-chart")
        n += write(trioSheet(entry), "m-rectangular-trio")
        n += write(sizeSheet(entry), "sizes")
        n += DesignSheets.writeAll(entry)
        return n
    }

    // write renders a sheet to a PNG at twice the point size, 1 on success.
    static func write(_ sheet: some View, _ name: String, scale: CGFloat = 2) -> Int {
        let r = ImageRenderer(content: sheet.environment(\.colorScheme, .dark))
        r.scale = scale
        guard let data = r.uiImage?.pngData() else { return 0 }
        try? data.write(to: dir.appendingPathComponent(name + ".png"))
        return 1
    }

    // header is a sheet's title and the forecast it reads.
    static func header(_ title: String, _ entry: SkuaEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 15, weight: .bold))
            Text("\(entry.stored?.place ?? ""), forecast as of \(entry.fc?.current.time.placeTime ?? "")")
                .font(.system(size: 10)).foregroundStyle(.gray)
        }
    }

    // columns are the two looks' column heads.
    static var columns: some View {
        HStack(spacing: 16) {
            Text("").frame(width: 74, alignment: .leading)
            Text("Full color").frame(width: 200, alignment: .leading)
            Text("Tinted").frame(width: 200, alignment: .leading)
        }
        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.gray)
    }

    // row is one line of a sheet: its name, then the full color and tinted
    // cells.
    static func row(_ name: String, _ view: AnyView, _ fam: WidgetFamily, size: CaseSize = CaseSize.sheet) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Text(name).font(.system(size: 10)).foregroundStyle(.gray).frame(width: 74, alignment: .leading)
            GalleryCell(content: view, family: fam, tinted: false, size: size).frame(width: 200, alignment: .leading)
            GalleryCell(content: view, family: fam, tinted: true, size: size).frame(width: 200, alignment: .leading)
        }
    }

    // page wraps a sheet's rows on the black of a watch face.
    static func page(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) { content() }
            .padding(14)
            .background(Color.black)
            .foregroundStyle(.white)
    }

    // itemSheet is one ready-made complication in each of its families.
    private static func itemSheet(_ item: GalleryItem, _ entry: SkuaEntry) -> some View {
        page {
            header(item.name, entry)
            columns
            ForEach(item.families, id: \.self) { fam in
                row(familyName(fam), item.view(entry), fam)
            }
        }
    }

    // metricSheet is every metric of the custom complication in one family.
    private static func metricSheet(_ fam: WidgetFamily, layout: RectLayout, _ entry: SkuaEntry) -> some View {
        let metrics = layout == .chart
            ? WeatherMetric.allCases.filter { m in entry.fc.map { MetricReader.series(m, $0, from: entry.date) != nil } ?? false }
            : WeatherMetric.allCases
        return page {
            header("Custom, \(familyName(fam).lowercased())\(layout == .chart ? ", value and chart" : "")", entry)
            columns
            ForEach(metrics, id: \.self) { m in
                row(m.title, AnyView(MetricView(entry: entry, metrics: [m], layout: layout)), fam)
            }
        }
    }

    // trioSheet is the custom rectangle's three-value layout.
    private static func trioSheet(_ entry: SkuaEntry) -> some View {
        let trios: [[WeatherMetric]] = CustomProvider.presets.map(\.1).filter { $0.layout == .trio }.map(\.metrics)
            + [[.highLow, .sun, .moon], [.visibility, .cloudCover, .pressure]]
        return page {
            header("Custom, rectangular, three values", entry)
            columns
            ForEach(Array(trios.enumerated()), id: \.offset) { _, t in
                row(t.map(\.label).joined(separator: ", "), AnyView(MetricView(entry: entry, metrics: t, layout: .trio)), .accessoryRectangular)
            }
        }
    }

    // sizeSheet shows a few complications at each case size's slots.
    private static func sizeSheet(_ entry: SkuaEntry) -> some View {
        let picks: [(GalleryItem, WidgetFamily)] = [
            (GalleryItem.items[0], .accessoryRectangular), (GalleryItem.items[1], .accessoryRectangular),
            (GalleryItem.items[0], .accessoryCircular), (GalleryItem.items[1], .accessoryCircular),
            (GalleryItem.items[7], .accessoryCircular), (GalleryItem.items[4], .accessoryCircular),
        ]
        return page {
            header("Case sizes", entry)
            HStack(spacing: 16) {
                Text("").frame(width: 74)
                ForEach(CaseSize.all, id: \.name) { Text($0.name).frame(width: 200, alignment: .leading) }
            }
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.gray)
            ForEach(Array(picks.enumerated()), id: \.offset) { _, p in
                HStack(spacing: 16) {
                    Text("\(p.0.name), \(familyName(p.1).lowercased())").font(.system(size: 10)).foregroundStyle(.gray)
                        .frame(width: 74, alignment: .leading)
                    ForEach(CaseSize.all, id: \.name) { size in
                        GalleryCell(content: p.0.view(entry), family: p.1, tinted: false, size: size)
                            .frame(width: 200, alignment: .leading)
                    }
                }
            }
        }
    }
}
#endif
