import CoreLocation
import SwiftUI

// MacPlaceSheet finds a place by name and adds it to the sidebar. The field
// has focus as soon as the sheet opens, Return takes the top result, and
// Escape closes the sheet.
struct MacPlaceSheet: View {
    @ObservedObject var places: PlacesStore
    // initialQuery fills the field when the sheet opens.
    var initialQuery = ""
    // onPick receives the chosen coordinate and name.
    let onPick: (CLLocationCoordinate2D, String) -> Void
    // onMyLocation re-requests the Mac's position.
    let onMyLocation: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [GeoResult] = []
    @State private var searching = false
    @State private var selection: GeoResult.ID?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a Place")
                .font(.title2.weight(.semibold))
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("City or town", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($focused)
                    .onSubmit { pickSelected() }
                if searching {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(fieldEdge, lineWidth: 1))
            list
            HStack {
                Button {
                    onMyLocation()
                    dismiss()
                } label: {
                    Label("Use My Location", systemImage: "location.fill")
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") { pickSelected() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(results.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460, height: 440)
        .onAppear {
            if query.isEmpty { query = initialQuery }
            focused = true
        }
        .task(id: query) { await search(query) }
        .background(Theme.isLight ? Theme.page : Color.clear)
        .preferredColorScheme(Theme.pageScheme)
    }

    // fieldEdge outlines the search field: the palette's hair on a dark
    // palette, and a faint ink line on a light page, where the hair is white.
    private var fieldEdge: Color {
        Theme.isLight ? Color.primary.opacity(0.12) : Theme.hair
    }

    // list shows the search results, or a short note when there are none.
    @ViewBuilder
    private var list: some View {
        if results.isEmpty {
            Text(note)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(results, selection: $selection) { r in
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name).font(.system(size: 14, weight: .semibold))
                    Text(r.region ?? "")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
                .tag(r.id)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { pick(r) }
            }
            .listStyle(.inset)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    // note explains the empty list.
    private var note: String {
        if query.trimmingCharacters(in: .whitespaces).count < 2 {
            return "Type a city or town to search."
        }
        return searching ? "Searching…" : "No places match “\(query)”."
    }

    // search waits for typing to pause, then looks the name up. A newer query
    // cancels this one, so stale results never replace fresh ones.
    private func search(_ q: String) async {
        let trimmed = q.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else {
            results = []
            searching = false
            return
        }
        searching = true
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let found = await geoSearch(trimmed)
        guard !Task.isCancelled else { return }
        results = found
        selection = found.first?.id
        searching = false
    }

    // pickSelected adds the highlighted result, or the top one.
    private func pickSelected() {
        guard let r = results.first(where: { $0.id == selection }) ?? results.first else { return }
        pick(r)
    }

    // pick saves the place, switches to it, and closes the sheet.
    private func pick(_ r: GeoResult) {
        places.add(SavedPlace(name: r.name, lat: r.latitude, lon: r.longitude, region: r.region))
        onPick(CLLocationCoordinate2D(latitude: r.latitude, longitude: r.longitude), r.name)
        dismiss()
    }
}
