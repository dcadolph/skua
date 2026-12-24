import SwiftUI

// SidebarHeader is a section title in the places pane, set like the hero's
// "Bonxie's log" so the pane reads as part of the same app.
struct SidebarHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 11, weight: .bold))
            .kerning(1.6)
            .foregroundStyle(Theme.pageMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
    }
}

// PlacesPane is the window's sidebar: the Mac's own position and every saved
// place as a quiet row, then the next few events with the weather they will
// get. It sits on a plain surface, apart from the dashboard's sky.
struct PlacesPane: View {
    // selection is the place on screen; setting it loads the new place.
    @Binding var selection: PlaceSelection?
    @ObservedObject private var store = MacController.shared.store
    @ObservedObject private var places = MacController.shared.places
    @ObservedObject private var glances = MacController.shared.glances
    @ObservedObject private var calendar = MacController.shared.calendar
    @ObservedObject private var location = MacController.shared.location

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                SidebarHeader(title: "Places")
                    .padding(.bottom, 4)
                PlaceRow(
                    name: "My Location", mine: true, glance: hereGlance,
                    waits: location.permission == .allowed && location.finding != .lost, seeking: location.isSeeking,
                    active: store.isDeviceFix)
                    .onTapGesture { selection = .here }
                ForEach(places.places) { p in
                    PlaceRow(
                        name: p.name, detail: sharesName(p) ? p.region : nil,
                        glance: store.isShowing(p) ? shownGlance ?? glances.glances[p.id] : glances.glances[p.id],
                        active: store.isShowing(p))
                        .onTapGesture { selection = .saved(p.id) }
                        .contextMenu {
                            Button("Remove \(p.name)", role: .destructive) {
                                places.remove(p)
                            }
                        }
                }
                ComingUp(
                    events: paneEvents, forecast: store.forecast, placeName: store.placeName,
                    notes: store.eventNotes)
                    .padding(.top, 20)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
        }
        .scrollIndicators(.never)
        .background {
            (Theme.isLight ? Theme.page : Theme.surface)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(pageEdge).frame(width: 1)
                }
                .ignoresSafeArea()
        }
    }

    // pageEdge is the line between the pane and the page beside it: the
    // palette's hair, or a faint ink line on a light page, where the hair is
    // white.
    private var pageEdge: Color {
        Theme.isLight ? Color.black.opacity(0.1) : Theme.hair
    }

    // shownGlance reads the place on screen from the forecast the dashboard
    // shows, so its row never disagrees with the hero.
    private var shownGlance: PlaceGlance? {
        store.forecast.map(PlaceGlance.init)
    }

    // hereGlance is the Mac's own position: the dashboard's forecast while
    // it is on screen, else its background glance.
    private var hereGlance: PlaceGlance? {
        #if DEBUG
        if SnapshotMode.isOn { return shownGlance }
        #endif
        if store.isDeviceFix, let g = shownGlance { return g }
        return glances.glances[PlaceGlances.hereKey]
    }

    // paneEvents is the calendar's events, or fixed samples in a debug
    // snapshot run, which never reads the calendar.
    private var paneEvents: [CalEvent] {
        #if DEBUG
        if SnapshotMode.isOn { return SnapshotMode.sampleEvents }
        #endif
        return calendar.events
    }

    // sharesName reports whether another saved place has the same name, so
    // its row needs the region to tell them apart.
    private func sharesName(_ p: SavedPlace) -> Bool {
        places.places.contains { $0.id != p.id && $0.name == p.name }
    }
}

// PlaceRow is one place as a quiet row: the name and conditions on the left,
// the temperature and the day's range on the right. The place on screen sits
// on a filled highlight, the way a Mac sidebar marks its selection.
struct PlaceRow: View {
    // name is the place's label.
    let name: String
    // detail tells apart two places with one name, nil when none is needed.
    var detail: String?
    // mine marks the Mac's own position.
    var mine = false
    // glance is the place's weather, nil until it arrives.
    let glance: PlaceGlance?
    // waits reports whether missing weather is on its way, so a row with none
    // coming shows no spinner.
    var waits = true
    // seeking reports a tapped search for the Mac under way, when a spinner
    // stands in for the location symbol.
    var seeking = false
    // active reports whether the place is the one on screen.
    let active: Bool

    @State private var hovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.pageText)
                        .lineLimit(1)
                        .accessibilityLabel(seeking ? "\(name), looking" : name)
                    if mine {
                        Image(systemName: "location.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.pageMuted)
                            .opacity(seeking ? 0 : 1)
                            .overlay {
                                if seeking { ProgressView().controlSize(.mini) }
                            }
                            .accessibilityHidden(seeking)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.pageMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let g = glance {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(f(g.tempC))°")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(Theme.pageText)
                        .monospacedDigit()
                    if let high = g.highC, let low = g.lowC {
                        Text("\(f(high))° / \(f(low))°")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.pageMuted)
                            .monospacedDigit()
                    }
                }
            } else if waits, !seeking {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill((Theme.isLight ? Color.black : Color.white).opacity(active ? 0.11 : hovering ? 0.05 : 0))
        }
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
    }

    // subtitle is the region when two places share a name, else the
    // conditions, blank until the weather arrives.
    private var subtitle: String {
        if let detail { return detail }
        return glance?.condition ?? " "
    }
}

// ComingUp is the pane's agenda: a row for each day the forecast reaches,
// seven to ten, with that day's sky, high, low, and rain chance, and under it
// the day's calendar events. An event within reach of the hourly forecast carries the
// temperature at its start, and the rain chance when it is 20% or more. An
// outdoor event with one of Bonxie's wildlife notes carries the note's title.
// On a light page each day is an ink tile, so its data colors stay on dark.
struct ComingUp: View {
    // events is everything the calendar store read.
    let events: [CalEvent]
    // forecast is the shown place's forecast.
    let forecast: Forecast?
    // placeName names the shown place in the section title.
    let placeName: String
    // notes are the wildlife notes for each outdoor event, keyed "e-" and the
    // event id.
    var notes: [String: [FieldNote]] = [:]

    // fewestDays and mostDays bound the agenda, today first; between them it
    // runs as far as the daily forecast goes.
    private static let fewestDays = 7
    private static let mostDays = 10
    // perDay caps the events listed under one day before a count of the rest.
    private static let perDay = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeader(title: placeName.isEmpty ? "Coming up" : "Coming up · \(placeName)")
                .padding(.bottom, 6)
            ForEach(dates, id: \.self) { day in
                dayBlock(day)
            }
        }
    }

    // dates is the start of today and each following day in the agenda.
    private var dates: [Date] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let reach = forecast?.daily.filter { PlaceClock.deviceDay($0.date) >= today }.count ?? 0
        let count = min(Self.mostDays, max(Self.fewestDays, reach))
        return (0..<count).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
    }

    // dayBlock is one day: its header with the day's weather, then its events.
    private func dayBlock(_ day: Date) -> some View {
        let list = eventsOn(day)
        let shown = list.prefix(Self.perDay)
        return VStack(alignment: .leading, spacing: 0) {
            dayHeader(day)
            ForEach(Array(shown)) { row($0) }
            if list.count > shown.count {
                Text("\(list.count - shown.count) more")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .padding(.leading, 80)
                    .padding(.vertical, 3)
            }
        }
        .padding(.bottom, 6)
        .background {
            if Theme.isLight {
                RoundedRectangle(cornerRadius: 10).fill(Theme.surface)
            }
        }
        .overlay(alignment: .top) {
            if !Theme.isLight {
                Rectangle().fill(Theme.hair).frame(height: 1).padding(.horizontal, 12)
            }
        }
        .padding(.bottom, Theme.isLight ? 6 : 0)
    }

    // dayHeader names the day and gives its sky, high and low, and the rain
    // chance when it is 20% or more.
    private func dayHeader(_ day: Date) -> some View {
        let d = forecast?.daily.first { Calendar.current.isDate(PlaceClock.deviceDay($0.date), inSameDayAs: day) }
        return HStack(spacing: 6) {
            dayName(dayLabel(day))
                .layoutPriority(1)
            Spacer(minLength: 4)
            if let d {
                dayWeather(d)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 9)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
    }

    // dayWeather is a day's rain chance when 20% or more, its sky, high, and
    // low, held on one line at its own width.
    private func dayWeather(_ d: DailyPoint) -> some View {
        HStack(spacing: 6) {
            if d.precipProb >= 20 {
                Text("\(d.precipProb)%")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.rain)
                    .monospacedDigit()
            }
            Image(systemName: conditionSymbol(d.condition, night: false))
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 12))
                .frame(width: 18)
            Text("\(f(d.highC))°")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)
                .monospacedDigit()
                .frame(width: 30, alignment: .trailing)
            Text("\(f(d.lowC))°")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
                .monospacedDigit()
                .frame(width: 28, alignment: .trailing)
        }
        .lineLimit(1)
        .fixedSize()
    }

    // eventsOn is the events that belong to a day, soonest first. An event
    // under way belongs to today.
    private func eventsOn(_ day: Date) -> [CalEvent] {
        let now = Date()
        return events
            .filter { $0.end > now && Calendar.current.isDate(max($0.start, now), inSameDayAs: day) }
            .sorted { $0.start < $1.start }
    }

    // row is one event: its start time, its title, and the weather it gets
    // when the hourly forecast reaches it, with any wildlife note's title on a
    // line of its own under the title and the weather, so it never truncates.
    private func row(_ e: CalEvent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            eventLine(e)
            if let note = notes["e-" + e.id]?.first {
                Label(note.title, systemImage: "binoculars.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.green)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 68)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    // eventLine is an event's start time, title, and weather. A row too narrow for
    // a named hazard and its chance keeps the name.
    private func eventLine(_ e: CalEvent) -> some View {
        let w = weather(for: e)
        return ViewThatFits(in: .horizontal) {
            eventRow(e, w, chance: true)
            eventRow(e, w, chance: w?.word == nil)
        }
    }

    // eventRow draws one event, with or without the number beside its weather.
    private func eventRow(_ e: CalEvent, _ w: EventWeather?, chance: Bool) -> some View {
        let started = e.start <= Date()
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(started ? "Now" : e.start.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(started ? Theme.amber : Theme.muted)
                .monospacedDigit()
                .frame(width: 58, alignment: .leading)
            Text(e.title)
                .font(.system(size: 13))
                .foregroundStyle(Theme.text.opacity(0.92))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let w {
                HStack(spacing: 6) {
                    if w.chance >= showerChance {
                        Text([w.word, chance ? "\(w.chance)%" : nil].compactMap(\.self).joined(separator: " "))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.rain)
                            .monospacedDigit()
                    }
                    Text("\(f(w.tempC))°")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.muted)
                        .monospacedDigit()
                }
                .lineLimit(1)
                .fixedSize()
            }
        }
    }

    // dayName sets a day's label on one line, never wrapped.
    private func dayName(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .fixedSize()
    }

    // dayLabel names a day: Today, Tomorrow, the short weekday, or the short
    // weekday and date once it is a week or more out, so two Wednesdays read
    // apart. Every weekday is short so the column reads as one.
    private func dayLabel(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInTomorrow(day) { return "Tomorrow" }
        let ahead = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: day).day ?? 0
        let weekday = Date.FormatStyle.dateTime.weekday(.abbreviated)
        return day.formatted(ahead >= 7 ? weekday.day() : weekday)
    }

    // EventWeather is the weather beside one event.
    private struct EventWeather {
        // tempC is the temperature of the hour it starts in.
        let tempC: Double
        // word names thunder, ice, snow, or sleet, nil for anything else.
        let word: String?
        // chance is how likely that is, or rain with no word.
        let chance: Int
    }

    // weather is what an event gets, read by the same rule the flight plan
    // grades with. Nil past the hourly forecast's reach,
    // where the day header carries the weather.
    private func weather(for e: CalEvent) -> EventWeather? {
        guard let fc = forecast else { return nil }
        let hours = windowHours(fc, start: e.start, end: e.end)
        guard let first = hours.first, let s = windowStats(hours) else { return nil }
        let falls = s.shown(for: gradeFromStats(s).hazard)
        return EventWeather(tempC: first.tempC, word: falls.name == "rain" ? nil : falls.name, chance: falls.chance)
    }
}

// MacPlacesSection is the Places part of the Mac's Settings: the saved
// places, each removable, and a way to add one.
struct MacPlacesSection: View {
    @ObservedObject private var places = MacController.shared.places
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Section("Places") {
            ForEach(places.places) { p in
                HStack {
                    Label(p.name, systemImage: "mappin.and.ellipse")
                    if let region = p.region {
                        Text(region)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        places.remove(p)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .help("Remove \(p.name)")
                }
            }
            Button {
                openWindow(id: MacScene.main)
                NSApp.activate(ignoringOtherApps: true)
                MacNavigation.shared.showPlaces = true
            } label: {
                Label("Add Place…", systemImage: "plus")
            }
        }
    }
}
