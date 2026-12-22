import SwiftUI
import WidgetKit

// StyleStore owns the app's look, the chosen everyday theme. Every change
// re-resolves Theme and bumps token, which the root view keys on so the whole
// interface redraws in the new palette.
@MainActor
final class StyleStore: ObservableObject {
    // themeID is the chosen everyday palette.
    @Published private(set) var themeID: String = Theme.active.id
    // token changes whenever the resolved palette changes.
    @Published private(set) var token: String = Theme.active.id

    // setTheme saves the everyday palette and repaints.
    func setTheme(_ id: String) {
        SharedStore.defaults.set(id, forKey: Theme.themeKey)
        themeID = id
        refresh()
    }

    // refresh re-resolves the palette, so a theme chosen on another device
    // takes hold, and tells the widgets.
    func refresh() {
        Theme.reload()
        if themeID != Theme.active.id {
            themeID = Theme.active.id
        }
        if token != Theme.active.id {
            token = Theme.active.id
        }
        objectWillChange.send()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
