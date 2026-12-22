import AppIntents

// PaletteChoice is the palette one widget draws in: the app's own, or one
// picked for this widget alone.
enum PaletteChoice: String, AppEnum {
    case match
    case storm
    case beach
    case night
    case forest
    case dusk
    case paper

    // typeDisplayRepresentation names the parameter in the widget editor.
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Palette" }

    // caseDisplayRepresentations labels each choice.
    static var caseDisplayRepresentations: [PaletteChoice: DisplayRepresentation] {
        [
            .match: "Match Skua",
            .storm: "Storm",
            .beach: "Beach",
            .night: "Night",
            .forest: "Forest",
            .dusk: "Dusk",
            .paper: "Paper",
        ]
    }

    // palette resolves the choice, reading the app's palette for match.
    var palette: Palette {
        self == .match ? Theme.active : Palette.named(rawValue)
    }
}
