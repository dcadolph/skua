#if DEBUG
import SwiftUI
import WidgetKit

// DesignSheets renders the design complications for capture: a contact sheet
// for each shape with every preset, sheets that run every metric through one
// template, the saved designs, a board of several together, and each preset
// alone as its own picture, full color and tinted.
@MainActor
enum DesignSheets {
    // family maps a design's shape to the gallery's family.
    static func family(_ f: DesignFamily) -> WidgetFamily {
        switch f {
        case .circular: .accessoryCircular
        case .corner: .accessoryCorner
        case .rectangular: .accessoryRectangular
        case .inline: .accessoryInline
        }
    }

    // view draws a design as its complication does.
    static func view(_ design: Design, _ entry: SkuaEntry) -> AnyView {
        AnyView(DesignComplicationView(design: design, entry: entry))
    }

    // writeAll renders every design sheet and picture, and returns how many
    // files it wrote.
    static func writeAll(_ entry: SkuaEntry) -> Int {
        var n = 0
        for fam in DesignFamily.allCases {
            n += GallerySheets.write(
                listSheet("Designs, \(fam.title.lowercased()), ready-made", DesignPresets.presets(for: fam), entry),
                "d-\(fam.rawValue)")
        }
        n += GallerySheets.write(listSheet("Ring, every value", each(.ring), entry), "d-values-ring")
        n += GallerySheets.write(listSheet("Half ring, every value", each(.half), entry), "d-values-half")
        n += GallerySheets.write(listSheet("Corner gauge, every value", each(.cornerGauge), entry), "d-values-corner")
        n += GallerySheets.write(listSheet("Three bars, every value", threes(.bars), entry), "d-values-bars")
        n += GallerySheets.write(listSheet("Three gauges, every value", threes(.trio), entry), "d-values-trio")
        n += GallerySheets.write(listSheet("Middle value, every value", middles, entry), "d-values-middle")
        n += GallerySheets.write(sizeSheet(entry), "d-sizes")
        let saved = DesignStore.saved()
        if !saved.isEmpty {
            n += GallerySheets.write(listSheet("Designs made in the iPhone builder", saved, entry), "d-saved")
        }
        n += GallerySheets.write(board(entry, tinted: false), "d-board-full", scale: 4)
        n += GallerySheets.write(board(entry, tinted: true), "d-board-tinted", scale: 4)
        for d in DesignPresets.all + saved {
            let fam = family(d.design.template.family)
            let key = d.isPreset ? String(d.id.dropFirst(7)).replacingOccurrences(of: ".", with: "-") : "saved-" + slug(d.name)
            n += GallerySheets.write(cell(d.design, fam, entry, tinted: false), "cell-\(key)-full", scale: 4)
            n += GallerySheets.write(cell(d.design, fam, entry, tinted: true), "cell-\(key)-tinted", scale: 4)
        }
        return n
    }

    // slug makes a file name from a design's name.
    private static func slug(_ name: String) -> String {
        String(name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" })
    }

    // each is one design per ring metric in a one-gauge template.
    private static func each(_ t: DesignTemplate) -> [SavedDesign] {
        WeatherMetric.ringChoices.map { SavedDesign(id: $0.rawValue, name: $0.title, design: Design(t, [$0, $0])) }
    }

    // threes are designs that run the ring metrics through a three-gauge
    // template, three at a time.
    private static func threes(_ t: DesignTemplate) -> [SavedDesign] {
        let all = WeatherMetric.ringChoices
        return stride(from: 0, to: all.count, by: 3).map { i in
            let three = (0..<3).map { all[min(i + $0, all.count - 1)] }
            return SavedDesign(id: "\(i)", name: three.map(\.label).joined(separator: ", "), design: Design(t, three))
        }
    }

    // middles are ring designs with each metric as the middle value around a
    // humidity ring.
    private static var middles: [SavedDesign] {
        WeatherMetric.valueChoices.map { SavedDesign(id: $0.rawValue, name: $0.title, design: Design(.ring, [.humidity, $0])) }
    }

    // listSheet is a sheet of designs, one to a row, full color beside
    // tinted.
    private static func listSheet(_ title: String, _ designs: [SavedDesign], _ entry: SkuaEntry) -> some View {
        GallerySheets.page {
            GallerySheets.header(title, entry)
            GallerySheets.columns
            ForEach(designs) { d in
                GallerySheets.row(d.name, view(d.design, entry), family(d.design.template.family))
            }
        }
    }

    // sizeSheet shows a few designs at each case size's slots.
    private static func sizeSheet(_ entry: SkuaEntry) -> some View {
        let picks = ["preset.c.rain-humidity-uv", "preset.c.temp-rain", "preset.c.wind", "preset.r.rain-humidity-uv",
                     "preset.r.rain-humidity", "preset.r.sky-bars", "preset.r.rain-text"]
            .compactMap { DesignStore.find($0) }
        return GallerySheets.page {
            GallerySheets.header("Designs at each case size", entry)
            HStack(spacing: 16) {
                Text("").frame(width: 74)
                ForEach(CaseSize.all, id: \.name) { Text($0.name).frame(width: 200, alignment: .leading) }
            }
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.gray)
            ForEach(picks) { d in
                HStack(spacing: 16) {
                    Text(d.name).font(.system(size: 10)).foregroundStyle(.gray).frame(width: 74, alignment: .leading)
                    ForEach(CaseSize.all, id: \.name) { size in
                        GalleryCell(content: view(d.design, entry), family: family(d.design.template.family), tinted: false, size: size)
                            .frame(width: 200, alignment: .leading)
                    }
                }
            }
        }
    }

    // cell is one design alone on black, for a picture of its own.
    private static func cell(_ design: Design, _ fam: WidgetFamily, _ entry: SkuaEntry, tinted: Bool) -> some View {
        GalleryCell(content: view(design, entry), family: fam, tinted: tinted, outlined: false)
            .padding(8)
            .background(Color.black)
    }

    // board lays several designs out together the way a face holds them: a
    // circle beside the time, a rectangle across the middle, and three
    // circles along the bottom. It is a composite on a plain black screen,
    // not a watch face, and the time is the forecast's own moment. A label
    // under it says so.
    private static func board(_ entry: SkuaEntry, tinted: Bool) -> some View {
        // pick finds a preset by its key.
        func pick(_ key: String) -> Design {
            DesignStore.find("preset." + key)?.design ?? Design(.ring)
        }
        // circle draws a circular preset.
        func circle(_ key: String) -> some View {
            GalleryCell(content: view(pick(key), entry), family: .accessoryCircular, tinted: tinted, outlined: false)
        }
        let rect = CaseSize.all[0]
        let place = entry.stored?.place ?? ""
        let asOf = entry.fc?.current.time.placeTime ?? ""
        let screen = VStack(spacing: 9) {
            HStack(alignment: .center) {
                circle("c.rain-humidity-uv")
                Spacer()
                Text(entry.date.placeHourMinute)
                    .font(.system(size: 44, weight: .medium, design: .rounded))
                    .foregroundStyle(tinted ? galleryTint : Color.white)
            }
            .padding(.horizontal, 6)
            GalleryCell(content: view(pick("r.rain-humidity-uv"), entry), family: .accessoryRectangular, tinted: tinted,
                        size: rect, outlined: false)
            HStack {
                circle("c.temp-rain")
                Spacer()
                circle("c.wind")
                Spacer()
                circle("c.daylight")
            }
            .padding(.horizontal, 6)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 14)
        .frame(width: 198, height: 242)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 38))
        return VStack(spacing: 6) {
            screen
            Text("Skua complications drawn together by the app.\n"
                + "\(place) forecast as of \(asOf), \(tinted ? "tinted" : "full color").\n"
                + "A composite, not a watch face.")
                .font(.system(size: 7))
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
                .fixedSize()
        }
        .padding(8)
        .background(Color.black)
    }
}
#endif
