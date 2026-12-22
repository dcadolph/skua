import SwiftUI

// CardFolds remembers which dashboard cards are folded down to their title on
// this Mac, and whether the radar card shows. Folding is a desk habit, so it
// stays on this Mac and never reaches the phone. Some cards start folded where
// another card already says the same, until the owner opens them.
@MainActor
final class CardFolds: ObservableObject {
    // folded holds the keys of the folded cards: a layout card's id, or
    // radarKey for the radar card.
    @Published private(set) var folded: Set<String> {
        didSet { UserDefaults.standard.set(Array(folded), forKey: Self.foldedKey) }
    }
    // opened holds the keys of cards that start folded and were opened.
    @Published private(set) var opened: Set<String> {
        didSet { UserDefaults.standard.set(Array(opened), forKey: Self.openedKey) }
    }
    // byDefault holds the keys of the cards that start folded on the page as
    // it stands now. The dashboard sets it and it is not stored.
    @Published var byDefault: Set<String> = []
    // radarShown reports whether the radar card is on the dashboard.
    @Published var radarShown: Bool {
        didSet { UserDefaults.standard.set(!radarShown, forKey: Self.radarHiddenKey) }
    }

    // radarKey is the radar card's fold key.
    static let radarKey = "radar"
    // foldedKey stores the folded card keys.
    private static let foldedKey = "skua.mac.foldedCards"
    // openedKey stores the opened keys of cards that start folded.
    private static let openedKey = "skua.mac.openedCards"
    // radarHiddenKey stores whether the radar card was removed.
    private static let radarHiddenKey = "skua.mac.radarHidden"

    init() {
        folded = Set(UserDefaults.standard.stringArray(forKey: Self.foldedKey) ?? [])
        opened = Set(UserDefaults.standard.stringArray(forKey: Self.openedKey) ?? [])
        radarShown = !UserDefaults.standard.bool(forKey: Self.radarHiddenKey)
    }

    // isFolded reports whether the card with key is folded.
    func isFolded(_ key: String) -> Bool {
        folded.contains(key) || (byDefault.contains(key) && !opened.contains(key))
    }

    // anyFolded reports whether any card on the page is folded.
    var anyFolded: Bool {
        !folded.isEmpty || !byDefault.subtracting(opened).isEmpty
    }

    // toggle folds an open card or opens a folded one.
    func toggle(_ key: String) {
        if isFolded(key) {
            folded.remove(key)
            opened.insert(key)
        } else {
            folded.insert(key)
            opened.remove(key)
        }
    }

    // unfoldAll opens every card.
    func unfoldAll() {
        folded.removeAll()
        opened.formUnion(byDefault)
    }

    // forget drops a removed card's fold, so it comes back as it would start.
    func forget(_ key: String) {
        folded.remove(key)
        opened.remove(key)
    }
}

// MacCard frames one dashboard card with its controls: a fold chevron while
// the pointer is over it, and Fold and Remove on a right-click. Folded, the
// card is a slim bar with its name, and a click opens it again.
struct MacCard<Content: View>: View {
    // key names the card in CardFolds.
    let key: String
    // name, icon, and tint label the folded bar and the menu items.
    let name: String
    let icon: String
    let tint: Color
    // onRemove takes the card off the dashboard, nil when it cannot be removed.
    var onRemove: (() -> Void)?
    @ViewBuilder let content: Content
    @ObservedObject private var folds = MacController.shared.folds
    @State private var hovering = false

    var body: some View {
        Group {
            if folds.isFolded(key) {
                bar
            } else {
                content
                    .overlay(alignment: .topTrailing) {
                        if hovering {
                            foldButton
                                .padding(8)
                                .transition(.opacity)
                        }
                    }
            }
        }
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
        .contextMenu {
            Button(folds.isFolded(key) ? "Unfold \(name)" : "Fold \(name)") { toggle() }
            if let onRemove {
                Divider()
                Button("Remove \(name)", role: .destructive) {
                    withAnimation(.snappy(duration: 0.25)) {
                        folds.forget(key)
                        onRemove()
                    }
                }
            }
        }
    }

    // bar is the folded card: its symbol, its name, and a chevron to open it.
    private var bar: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .typeFont(size: 12, weight: .semibold)
                .foregroundStyle(tint)
            Text(name)
                .typeFont(.subheadline, design: .serif)
                .foregroundStyle(Theme.muted)
            Spacer(minLength: 8)
            Image(systemName: "chevron.down")
                .typeFont(size: 11, weight: .bold)
                .foregroundStyle(.white.opacity(hovering ? 0.9 : 0.5))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 20).fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: 20).fill(Color.black.opacity(0.45))
        }
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.hair, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 20))
        .onTapGesture { toggle() }
        .help("Unfold \(name)")
    }

    // foldButton is the round chevron that folds an open card.
    private var foldButton: some View {
        Button {
            toggle()
        } label: {
            Image(systemName: "chevron.up")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 22, height: 22)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.15), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Fold \(name)")
    }

    // toggle folds or opens the card.
    private func toggle() {
        withAnimation(.snappy(duration: 0.25)) { folds.toggle(key) }
    }
}

// CardsMenu adds cards to the dashboard, opens folded ones, and leads to the
// full editor. Adding a card the layout already holds but hides turns that one
// back on, so it keeps its settings.
struct CardsMenu: View {
    @ObservedObject private var layout = MacController.shared.layout
    @ObservedObject private var folds = MacController.shared.folds

    var body: some View {
        Menu {
            Section("Add a Card") {
                if !folds.radarShown {
                    Button {
                        folds.radarShown = true
                    } label: {
                        Label("Radar", systemImage: "dot.radiowaves.left.and.right")
                    }
                }
                ForEach(addable) { kind in
                    Button {
                        add(kind)
                    } label: {
                        Label(kind.name, systemImage: kind.icon)
                    }
                }
            }
            Divider()
            Button("Unfold All Cards") {
                withAnimation(.snappy(duration: 0.25)) { folds.unfoldAll() }
            }
            .disabled(!folds.anyFolded)
            Button("Customize Dashboard…") {
                MacNavigation.shared.showLayout = true
            }
        } label: {
            Label("Cards", systemImage: "square.grid.2x2")
        }
        .help("Add, unfold, or customize the dashboard's cards")
    }

    // addable lists the catalog entries that are hidden or not yet placed.
    private var addable: [ComponentKind] {
        componentCatalog.filter { kind in
            let placed = layout.components.filter { $0.kind == kind.id }
            return kind.multi || placed.isEmpty || placed.allSatisfy { !$0.on }
        }
    }

    // add shows a hidden card of the kind, or places a new one.
    private func add(_ kind: ComponentKind) {
        withAnimation(.snappy(duration: 0.25)) {
            if !kind.multi, let i = layout.components.firstIndex(where: { $0.kind == kind.id && !$0.on }) {
                layout.components[i].on = true
            } else {
                layout.add(kind.id)
            }
        }
    }
}
