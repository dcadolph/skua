#if os(iOS)
import SwiftUI
import WidgetKit

// PreviewTint is a face color the builder can show a tinted design in.
struct PreviewTint: Identifiable, Equatable {
    // name is the color's name, for VoiceOver.
    let name: String
    // color is the face color.
    let color: Color
    var id: String { name }

    // all are the face colors offered.
    static let all = [
        PreviewTint(name: "Orange", color: Color(red: 1.0, green: 0.62, blue: 0.24)),
        PreviewTint(name: "Blue", color: Color(red: 0.36, green: 0.68, blue: 1.0)),
        PreviewTint(name: "Green", color: Color(red: 0.42, green: 0.9, blue: 0.56)),
        PreviewTint(name: "Pink", color: Color(red: 1.0, green: 0.48, blue: 0.7)),
        PreviewTint(name: "White", color: Color(white: 0.95)),
    ]
}

// DesignCard draws a design on the black of a watch face, at a multiple of
// its real size, from the forecast right now.
struct DesignCard: View {
    // design is what to draw.
    let design: Design
    // forecast is the forecast read, nil before the first load.
    let forecast: Forecast?
    // look is the full color or tinted look.
    var look = GaugeLook.full
    // scale multiplies the slot's size.
    var scale: CGFloat = 1
    // pad is the black margin around the design.
    var pad: CGFloat = 10

    var body: some View {
        let s = DesignPreview.size(design.template.family)
        Group {
            if let forecast {
                DesignPreview(design: design, fc: forecast, date: Date(), look: look, scale: scale)
            } else {
                Text("No forecast yet")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .frame(width: s.width * scale, height: s.height * scale)
            }
        }
        .padding(pad)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.hair, lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }
}

// DesignBuilderView is where the person makes watch complications of their
// own: a list of the designs they saved, and the templates a new one starts
// from. Saved designs go to the watch, where a face picks one when its
// complications are edited.
struct DesignBuilderView: View {
    // forecast is the forecast the previews read, nil before the first load.
    let forecast: Forecast?
    // place names where the forecast is for.
    let place: String
    // open names a design or template a debug capture opens at once, nil
    // for the list.
    var open: String? = nil

    // designs are the saved designs.
    @State private var designs = DesignStore.saved()
    // editing is the design in the editor, nil for the list.
    @State private var editing: SavedDesign?
    // opened records that a capture's design was opened, so it opens once.
    @State private var opened = false

    var body: some View {
        List {
            Section {
                if designs.isEmpty {
                    Text("Nothing saved yet. Pick a template below to make your first one.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                ForEach(designs) { d in
                    Button {
                        editing = d
                    } label: {
                        row(d.design, title: d.name, detail: "\(d.design.template.title), \(d.design.template.family.title.lowercased())",
                            trailing: "chevron.right")
                    }
                }
                .onDelete { at in
                    designs.remove(atOffsets: at)
                    persist()
                }
            } header: {
                Text("Your designs")
            } footer: {
                Text(previewNote)
            }
            ForEach(DesignFamily.allCases, id: \.self) { family in
                Section("\(family.title) templates") {
                    ForEach(DesignTemplate.templates(for: family), id: \.self) { t in
                        Button {
                            editing = SavedDesign(
                                id: UUID().uuidString, name: DesignStore.newName(t, among: designs), design: Design(t))
                        } label: {
                            row(Design(t), title: t.title, detail: t.about, trailing: "plus.circle.fill")
                        }
                        .disabled(designs.count >= DesignStore.limit)
                    }
                }
            }
            Section {
                Text("Saved designs go to your watch. Touch and hold a watch face, tap Edit, pick a complication slot, and choose Skua ring, Skua gauges, Skua corner gauge, or Skua line. Your designs are listed under Saved design.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            } header: {
                Text("On your watch")
            } footer: {
                if designs.count >= DesignStore.limit {
                    Text("You have \(DesignStore.limit) designs, the most Skua keeps. Delete one to make another.")
                }
            }
            Section {
                Text("The same designs work as iPhone widgets. Touch and hold the Lock Screen or Home Screen, add Skua rings, Skua gauges, or Skua line, then tap the widget to pick a design and a place.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            } header: {
                Text("On your iPhone")
            }
        }
        .navigationTitle("Watch complications")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $editing) { d in
            DesignEditor(
                draft: d, isNew: !designs.contains { $0.id == d.id }, forecast: forecast, place: place,
                taken: designs.filter { $0.id != d.id }.map(\.name)
            ) { saved in
                if let i = designs.firstIndex(where: { $0.id == saved.id }) {
                    designs[i] = saved
                } else {
                    designs.append(saved)
                }
                persist()
            } onDelete: {
                designs.removeAll { $0.id == d.id }
                persist()
            }
        }
        .onAppear {
            guard !opened, let open else { return }
            opened = true
            if let d = designs.first(where: { $0.id == open || $0.name == open }) {
                editing = d
            } else if let t = DesignTemplate(rawValue: open) {
                editing = SavedDesign(id: UUID().uuidString, name: DesignStore.newName(t, among: designs), design: Design(t))
            }
        }
    }

    // previewNote says where the previews' numbers come from.
    private var previewNote: String {
        guard forecast != nil else { return "Previews fill in once the forecast loads." }
        return place.isEmpty ? "Previews show the forecast right now." : "Previews show the forecast for \(place) right now."
    }

    // persist saves the designs and sends them to the watch.
    private func persist() {
        DesignStore.save(designs)
        designs = DesignStore.saved()
        WatchLink.shared.designsEdited()
        PhoneDesignShape.allCases.forEach { WidgetCenter.shared.reloadTimelines(ofKind: $0.kind) }
    }

    // row is a design's preview beside its name and a line about it.
    private func row(_ design: Design, title: String, detail: String, trailing: String) -> some View {
        HStack(spacing: 12) {
            DesignCard(design: design, forecast: forecast, scale: Self.rowScale(design.template.family), pad: 6)
                .frame(width: 132, height: 72)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.text)
                Text(detail).font(.footnote).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: trailing).foregroundStyle(trailing == "chevron.right" ? Theme.muted : Theme.accent)
        }
    }

    // rowScale fits a family's slot into a list row's preview.
    private static func rowScale(_ family: DesignFamily) -> CGFloat {
        switch family {
        case .circular: 1.1
        case .corner: 0.7
        case .rectangular, .inline: 0.62
        }
    }
}

// DesignEditor sets up one design: its name and the metric in each slot,
// with a live preview in full color and tinted, drawn from the forecast right
// now. A slot that draws a scale offers only the metrics that have one.
struct DesignEditor: View {
    // draft is the design being edited.
    @State var draft: SavedDesign
    // isNew reports a design not saved yet.
    let isNew: Bool
    // forecast is the forecast the preview reads, nil before the first load.
    let forecast: Forecast?
    // place names where the forecast is for.
    let place: String
    // taken are the other designs' names.
    let taken: [String]
    // onSave takes the finished design.
    let onSave: (SavedDesign) -> Void
    // onDelete removes the design.
    let onDelete: () -> Void

    // tint is the face color the tinted preview shows.
    @State private var tint = PreviewTint.all[0]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let template = draft.design.template
        List {
            Section {
                preview
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            } footer: {
                Text(forecast == nil ? "The preview fills in once the forecast loads."
                     : "Live from the forecast\(place.isEmpty ? "" : " for \(place)") right now. A tinted face colors one part and turns the rest white.")
            }
            Section("Name") {
                TextField(template.title, text: $draft.name)
                    .submitLabel(.done)
            }
            Section {
                ForEach(Array(template.slots.enumerated()), id: \.offset) { i, slot in
                    VStack(alignment: .leading, spacing: 3) {
                        Picker(slot.title, selection: metric(i)) {
                            ForEach(slot.choices, id: \.self) { m in
                                Label(m.title, systemImage: m.symbol).tag(m)
                            }
                        }
                        .tint(Theme.accent)
                        if let note = scaleNote(i, slot) {
                            Text(note).font(.footnote).foregroundStyle(Theme.muted)
                        }
                    }
                }
            } header: {
                Text("\(template.title), \(template.family.title.lowercased())")
            } footer: {
                Text(slotNote(template))
            }
            Section {
                Button(isNew ? "Save design" : "Save changes") { save() }
                    .fontWeight(.semibold)
                    .tint(Theme.accent)
                if !isNew {
                    Button("Delete design", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(isNew ? "New design" : "Edit design")
        .navigationBarTitleDisplayMode(.inline)
    }

    // preview is the design in full color and tinted, side by side for the
    // small shapes and stacked for the wide ones, with the face colors to
    // try under it.
    @ViewBuilder
    private var preview: some View {
        let family = draft.design.template.family
        let scale = Self.scale(family)
        let full = labeled("Full color", DesignCard(design: draft.design, forecast: forecast, scale: scale))
        let tinted = labeled("Tinted", DesignCard(design: draft.design, forecast: forecast, look: .tinted(tint.color), scale: scale))
        VStack(spacing: 12) {
            if family == .circular || family == .corner {
                HStack(spacing: 14) {
                    full
                    tinted
                }
            } else {
                full
                tinted
            }
            HStack(spacing: 12) {
                Text("Face color").font(.footnote).foregroundStyle(Theme.muted)
                ForEach(PreviewTint.all) { t in
                    Button {
                        tint = t
                    } label: {
                        Circle()
                            .fill(t.color)
                            .frame(width: 24, height: 24)
                            .overlay(Circle().stroke(Theme.text, lineWidth: tint == t ? 2 : 0).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t.name)
                }
            }
        }
    }

    // labeled puts a caption over a preview card.
    private func labeled(_ caption: String, _ card: some View) -> some View {
        VStack(spacing: 5) {
            Text(caption).font(.caption).foregroundStyle(Theme.muted)
            card
        }
    }

    // scale is how much larger than life a family's preview is drawn.
    private static func scale(_ family: DesignFamily) -> CGFloat {
        switch family {
        case .circular: 2.4
        case .corner: 1.5
        case .rectangular, .inline: 1.55
        }
    }

    // metric binds a slot's picker to the draft.
    private func metric(_ i: Int) -> Binding<WeatherMetric> {
        Binding {
            draft.design.metric(i)
        } set: { m in
            var slots = draft.design.fitted.slots
            slots[i] = m
            draft.design = Design(draft.design.template, slots)
        }
    }

    // scaleNote says where a ring's value sits on its scale right now, nil
    // for a slot with no scale or a forecast without the value.
    private func scaleNote(_ i: Int, _ slot: DesignSlot) -> String? {
        guard slot.ranged, let forecast else { return nil }
        return GaugeReader.read(draft.design.metric(i), forecast, at: Date()).map(DesignText.scaleNote)
    }

    // slotNote explains what the template's slots take.
    private func slotNote(_ t: DesignTemplate) -> String {
        let ranged = t.slots.contains { $0.ranged }, open = t.slots.contains { !$0.ranged }
        if ranged && open {
            return "A ring takes a value that has a scale. The middle value or text line takes any value."
        }
        return ranged ? "Each gauge takes a value that has a scale." : "Each place on the line takes any value."
    }

    // save names the design when the name was left empty or is taken, hands
    // it back, and closes the editor.
    private func save() {
        var out = draft
        out.design = out.design.fitted
        out.name = out.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.name.isEmpty || taken.contains(out.name) {
            let others = taken.map { SavedDesign(id: $0, name: $0, design: out.design) }
            out.name = out.name.isEmpty ? DesignStore.newName(out.design.template, among: others) : Self.unique(out.name, taken)
        }
        onSave(out)
        dismiss()
    }

    // unique adds a number to a name another design already has.
    private static func unique(_ name: String, _ taken: [String]) -> String {
        var n = 2
        while taken.contains("\(name) \(n)") { n += 1 }
        return "\(name) \(n)"
    }
}
#endif
