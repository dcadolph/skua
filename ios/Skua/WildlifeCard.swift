import SwiftUI

// WildlifeCard is the home of what people reported near the place lately: the
// creature of the day with a large photo and a fact, Bonxie's field notes for
// today, then the nearby list by group. Every species named is a real report,
// never an estimate. Wildlife is nil when the reports could not be fetched,
// and the card then holds her notes alone. In a card that fills a cell of a
// set height, it lists as many groups as fit and leaves out the rest.
struct WildlifeCard: View {
    let wildlife: Wildlife?
    let notes: [FieldNote]
    @Environment(\.cardFills) private var fills
    @Environment(\.dynamicTypeSize) private var textSize

    // large reports an accessibility text size, where names and counts stack and wrap.
    private var large: Bool { textSize.isAccessibilitySize }

    // wraps reports a text size above the default, where names and the fact take
    // the lines they need instead of being shrunk or cut.
    private var wraps: Bool { TextLayout(textSize) != .across }

    // birdRows is how many birds the list shows.
    private static let birdRows = 5
    // otherRows is how many species each other group shows.
    private static let otherRows = 3
    // photoHeight is the creature of the day's photo height. Its width fills
    // the card.
    #if os(macOS)
    private static let photoHeight: CGFloat = 210
    #else
    private static let photoHeight: CGFloat = 190
    #endif
    // factLines is how many lines the fact may take. The room is held even for
    // a short fact, so the creature's block keeps one height from day to day.
    private static let factLines = 5
    // creditLines is the room held for the photo credit, which may still grow
    // past it so the license always shows.
    private static let creditLines = 2
    // groupNames names, in prose, every group the reports cover, keyed like
    // the core's groups, so the card can say which have nothing reported.
    private static let groupNames: [(key: String, name: String)] = [
        ("birds", "birds"), ("mammals", "mammals"), ("reptiles", "reptiles"), ("amphibians", "amphibians"),
        ("butterflies", "butterflies"), ("dragonflies", "dragonflies and damselflies"),
    ]
    // noDerivs are the photo licenses that forbid changes, so their photos
    // are shown whole rather than cropped.
    private static let noDerivs: Set<String> = ["cc-by-nd", "cc-by-nc-nd"]

    var body: some View {
        if fills, let count = wildlife?.groups.count, count > 0 {
            ViewThatFits(in: .vertical) {
                ForEach(Array((0...count).reversed()), id: \.self) { section(groups: $0) }
            }
        } else {
            section(groups: nil)
        }
    }

    // section is the whole card with the first groups of the list, or every
    // group when groups is nil. The line naming the quiet groups shows only
    // under the full list.
    private func section(groups shownGroups: Int?) -> some View {
        GlassSection(title: "Wildlife nearby", icon: "binoculars.fill", tint: Theme.green) {
            if let today = wildlife?.today {
                creature(today)
            }
            if !notes.isEmpty {
                fieldNotes
            }
            if let wildlife {
                if wildlife.groups.isEmpty {
                    bonxieLine(
                        "Nobody has logged any wildlife within \(radius(wildlife)) lately. Quiet spells happen, "
                            + "in small towns and in the colder months especially. If you spot something, "
                            + "iNaturalist would be glad of the report, and so would I.")
                } else {
                    let all = wildlife.groups.count
                    ForEach(wildlife.groups.prefix(shownGroups ?? all)) { group($0) }
                    if (shownGroups ?? all) == all, let quiet = quietGroups(wildlife) {
                        bonxieLine(
                            "No reports lately of \(quiet) here. Some keep out of sight for part of the year, "
                                + "so I keep checking.")
                    }
                }
                Text("Research grade reports from iNaturalist within \(radius(wildlife)).")
                    .typeFont(.caption2)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // creature is the creature of the day: the photo and its credit, the
    // names, reports for a bird, and the fact with its credit. Its height
    // holds steady whatever the day's creature.
    private func creature(_ today: Featured) -> some View {
        let s = today.species
        return VStack(alignment: .leading, spacing: 8) {
            photo(s)
            if !s.photoCredit.isEmpty {
                // The credit wraps rather than truncates, so its license always shows.
                held(lines: Self.creditLines, font: { $0.typeFont(.caption2) }) {
                    Text(credit(s))
                        .typeFont(.caption2)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Creature of the day")
                    .typeFont(.caption, weight: .semibold)
                    .foregroundStyle(Theme.green)
                SideRow(alignment: .firstTextBaseline) {
                    Text(s.name)
                        .typeFont(.title3, weight: .semibold, italic: s.common.isEmpty)
                        .foregroundStyle(Theme.text)
                        .lineLimit(wraps ? nil : 1)
                        .minimumScaleFactor(wraps ? 1 : 0.8)
                    if !large { Spacer(minLength: 8) }
                    if s.group == "birds" {
                        Text(reports(s.count) + " this week")
                            .typeFont(.caption)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: !large, vertical: true)
                    }
                }
                Text(s.common.isEmpty ? " " : s.scientific)
                    .typeFont(.caption, italic: true)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(wraps ? nil : 1)
            }
            held(lines: Self.factLines, font: { $0.typeFont(.callout, design: .serif) }) {
                Text(today.fact.isEmpty
                    ? "I have no notes of my own on this one yet. Its iNaturalist page has more." : today.fact)
                    .typeFont(.callout, design: .serif)
                    .foregroundStyle(Theme.text)
                    .lineLimit(wraps ? nil : Self.factLines)
            }
            SideRow(alignment: .firstTextBaseline) {
                if !today.fact.isEmpty {
                    Text(factCredit(today))
                        .typeFont(.caption2)
                        .foregroundStyle(Theme.muted)
                        .tint(Theme.green)
                }
                if !large { Spacer(minLength: 8) }
                if let url = URL(string: s.url) {
                    Link("More on iNaturalist", destination: url)
                        .typeFont(.caption, weight: .semibold)
                        .foregroundStyle(Theme.green)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: !large, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // photo is the creature's photo across the card at a fixed height, or a
    // drawn tile when it has none. A photo whose license forbids changes is
    // shown whole on a plain ground instead of cropped to fill.
    private func photo(_ s: WildlifeSpecies) -> some View {
        Theme.elevated
            .frame(maxWidth: .infinity)
            .frame(height: Self.photoHeight)
            .overlay {
                if let url = URL(string: s.photoUrl), !s.photoUrl.isEmpty {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            if Self.noDerivs.contains(s.photoLicense) {
                                image.resizable().scaledToFit()
                            } else {
                                image.resizable().scaledToFill()
                            }
                        case .failure:
                            tile(s.group)
                        default:
                            Color.clear
                        }
                    }
                } else {
                    tile(s.group)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityLabel("Photo of \(s.name)")
    }

    // tile is the drawn stand-in for a creature with no usable photo: the
    // group's mark on a soft green ground.
    private func tile(_ group: String) -> some View {
        ZStack {
            LinearGradient(
                colors: [Theme.green.opacity(0.28), Theme.green.opacity(0.06)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: symbol(group))
                .typeFont(size: 64, weight: .light)
                .foregroundStyle(Theme.green.opacity(0.75))
        }
    }

    // fieldNotes is Bonxie's notes for today under a small kicker.
    private var fieldNotes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("BONXIE'S FIELD NOTES")
                .typeFont(size: 10, relativeTo: .caption, weight: .bold)
                .kerning(1.4)
                .foregroundStyle(Theme.muted)
            ForEach(notes, id: \.self) { n in
                VStack(alignment: .leading, spacing: 3) {
                    Label(n.title, systemImage: noteSymbol(n.kind))
                        .typeFont(.subheadline, weight: .semibold)
                        .foregroundStyle(Theme.accent)
                    Text(n.text)
                        .typeFont(.body, design: .serif)
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // group is one group's most reported species under its name and window.
    // Birds carry their report counts. The rest are reported too rarely for a
    // count to mean much, so their rows have none.
    private func group(_ g: WildlifeGroup) -> some View {
        let birds = g.key == "birds"
        let shown = g.species.prefix(birds ? Self.birdRows : Self.otherRows)
        return VStack(alignment: .leading, spacing: 5) {
            SideRow(alignment: .firstTextBaseline, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: symbol(g.key))
                        .typeFont(size: 11, relativeTo: .caption, weight: .semibold)
                        .foregroundStyle(Theme.green)
                    Text(g.label)
                        .typeFont(.caption, weight: .semibold)
                        .foregroundStyle(Theme.text)
                }
                if !large { Spacer(minLength: 8) }
                Text("Last \(g.days) days")
                    .typeFont(.caption2)
                    .foregroundStyle(Theme.muted)
            }
            ForEach(Array(shown)) { s in
                SideRow(alignment: .firstTextBaseline) {
                    speciesName(s)
                    if !large { Spacer(minLength: 8) }
                    if birds {
                        Text(reports(s.count))
                            .typeFont(.caption)
                            .foregroundStyle(Theme.muted)
                            .monospacedDigit()
                    }
                }
            }
            if g.species.count > shown.count {
                Text("and \(g.species.count - shown.count) more")
                    .typeFont(.caption)
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // speciesName is a species' name in a group list, opening its Wikipedia
    // article when tapped, with a small arrow to say so.
    @ViewBuilder
    private func speciesName(_ s: WildlifeSpecies) -> some View {
        let name = Text(s.name)
            .typeFont(.subheadline, italic: s.common.isEmpty)
            .foregroundStyle(Theme.text)
            .lineLimit(wraps ? nil : 1)
            .multilineTextAlignment(.leading)
        if let url = s.articleURL {
            Link(destination: url) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    name
                    Image(systemName: "arrow.up.right")
                        .typeFont(size: 9, relativeTo: .caption, weight: .semibold)
                        .foregroundStyle(Theme.muted)
                        .accessibilityHidden(true)
                }
            }
            .help("Read about \(s.name) on Wikipedia")
            .accessibilityHint("Opens its Wikipedia article")
        } else {
            name
        }
    }

    // bonxieLine is a quiet line in Bonxie's voice for an empty list or group.
    private func bonxieLine(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "binoculars")
                .typeFont(.subheadline)
                .foregroundStyle(Theme.green)
            Text(text)
                .typeFont(.callout, design: .serif)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // held sets content over room for a fixed number of lines in the same
    // font, so the block keeps its height when the content runs short.
    private func held<C: View, F: View>(
        lines: Int, font: (Text) -> F, @ViewBuilder _ content: () -> C
    ) -> some View {
        ZStack(alignment: .topLeading) {
            font(Text(Array(repeating: " ", count: lines).joined(separator: "\n")))
                .hidden()
                .accessibilityHidden(true)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // quietGroups names the groups with nothing reported, like "reptiles or
    // amphibians", nil when every group has reports.
    private func quietGroups(_ w: Wildlife) -> String? {
        let names = Self.groupNames.filter { g in !w.groups.contains { $0.key == g.key } }.map(\.name)
        switch names.count {
        case 0: return nil
        case 1: return names[0]
        case 2: return "\(names[0]) or \(names[1])"
        default: return names.dropLast().joined(separator: ", ") + ", or " + names[names.count - 1]
        }
    }

    // credit is the photo's credit with its license. The core's credit names
    // the license in nearly every case, and one it lacks is added.
    private func credit(_ s: WildlifeSpecies) -> String {
        let label = licenseLabel(s.photoLicense)
        let base = "Photo " + s.photoCredit
        guard !label.isEmpty, !s.photoCredit.localizedCaseInsensitiveContains(label) else { return base }
        return base + " (\(label))"
    }

    // licenseLabel writes a license code as people read it, like "CC BY-NC"
    // for cc-by-nc, empty when there is none.
    private func licenseLabel(_ code: String) -> String {
        switch code {
        case "": return ""
        case "pd": return "public domain"
        case "cc0": return "CC0"
        default:
            let up = code.uppercased()
            return up.hasPrefix("CC-") ? "CC " + up.dropFirst(3) : up
        }
    }

    // factCredit names the fact's source and license, as CC BY-SA asks,
    // linking the article when it is known and the license always.
    private func factCredit(_ today: Featured) -> AttributedString {
        var source = AttributedString("Wikipedia")
        if !today.factUrl.isEmpty, let url = URL(string: today.factUrl) {
            source.link = url
        }
        var license = AttributedString("CC BY-SA 4.0")
        license.link = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")
        return AttributedString("From ") + source + AttributedString(", ") + license
    }

    // symbol is the mark for a group.
    private func symbol(_ group: String) -> String {
        switch group {
        case "birds": "bird.fill"
        case "mammals": "pawprint.fill"
        case "reptiles": "tortoise.fill"
        case "amphibians": "lizard.fill"
        default: "ladybug.fill"
        }
    }

    // noteSymbol is the mark for a note's kind.
    private func noteSymbol(_ kind: String) -> String {
        switch kind {
        case "front": "barometer"
        case "freeze": "snowflake"
        case "rain": "cloud.rain"
        case "wind": "wind"
        case "cold": "thermometer.snowflake"
        case "heat": "sun.max"
        case "migration": "bird"
        case "chorus": "sunrise"
        case "wings": "ladybug"
        case "bask": "sun.min"
        case "dusk": "sunset"
        default: "binoculars"
        }
    }

    // radius states how far the reports reach in the chosen units.
    private func radius(_ w: Wildlife) -> String {
        imperialUnits()
            ? "\(Int((Double(w.radiusKm) * 0.621371).rounded())) miles"
            : "\(w.radiusKm) km"
    }

    // reports words a report count, like "1 report" or "17 reports".
    private func reports(_ n: Int) -> String {
        n == 1 ? "1 report" : "\(n) reports"
    }
}
