package skua

import (
	"fmt"
	"hash/fnv"
	"math"
	"slices"
	"strings"
	"time"
)

// Field note thresholds. Migration and the dawn chorus are read for the
// northern hemisphere only, since their seasons flip south of the equator.
const (
	// migrationMaxRainPct is the highest hourly rain chance a migration night allows.
	migrationMaxRainPct = 30
	// migrationMaxRainMM is the most rain a migration night may total.
	migrationMaxRainMM = 0.5
	// migrationMinWindKph is the slowest mean wind that still counts as a tailwind.
	migrationMinWindKph = 5.0
	// tailwindSpreadDeg is how far the mean wind may sit from due south or north.
	tailwindSpreadDeg = 60.0
	// glassDropHPa is the fall over the next twelve hours that marks a front.
	glassDropHPa = 4.0
	// hollowBonesDropHPa is the fall big enough for Bonxie's hollow bones line.
	hollowBonesDropHPa = 6.0
	// hollowBonesEvery is the hollow bones cycle in days. Big drops land on its
	// day rarely enough to keep the line near once a month.
	hollowBonesEvery = 10
	// chorusLead is how long before sunrise the dawn chorus starts.
	chorusLead = 40 * time.Minute
	// chorusMaxWindKph is the windiest dawn still worth listening to.
	chorusMaxWindKph = 15.0
	// freezeMinRecordDays is the shortest record that can call a freeze the first.
	freezeMinRecordDays = 30
)

// FieldNote is one entry in Bonxie's field notes: something happening worth a
// look, worded as conditions and tendencies and never as a count or a chance.
// Each note covers a window of hours, so the apps can show the note for any
// hour, or for an event, without asking the core again.
type FieldNote struct {
	// Kind names the rule that wrote the note, like front or wings.
	Kind string `json:"kind"`
	// Title is the short heading for the entry.
	Title string `json:"title"`
	// Text is the entry itself.
	Text string `json:"text"`
	// Group is the key of the wildlife group the note is about, empty for a
	// note about the weather alone.
	Group string `json:"group,omitempty"`
	// Start is when the note's window opens.
	Start time.Time `json:"start"`
	// End is when the note's window closes.
	End time.Time `json:"end"`
}

// NoteOpts is what the note engine reads besides the forecast.
type NoteOpts struct {
	// History is the recent weather record, empty when unknown.
	History History
	// Wildlife is what was reported nearby, nil when unknown, which keeps
	// every note about animals quiet.
	Wildlife *Wildlife
	// Imperial speaks Fahrenheit.
	Imperial bool
	// Bonxie allows her rationed lines.
	Bonxie bool
	// Zone is the zone times are spoken in, UTC when nil.
	Zone *time.Location
}

// noteCtx is what one rule reads.
type noteCtx struct {
	// f is the forecast.
	f Forecast
	// opts are the engine's options.
	opts NoteOpts
	// zone is the zone times are spoken in.
	zone *time.Location
	// hours are the forecast hours from the current one on.
	hours []hourCtx
	// nouns names the animals the rule may speak of, empty for weather rules.
	nouns string
}

// noteRule is one named rule in the engine.
type noteRule struct {
	// kind names the rule, and matches its rows in the trait table.
	kind string
	// notes returns the rule's notes, one per window it finds.
	notes func(c noteCtx) []FieldNote
}

// noteRules are every rule, most pressing first. A rule with rows in the
// trait table speaks only when its gates open, and the rest speak of the
// weather alone.
var noteRules = []noteRule{ //nolint:gochecknoglobals // Fixed table.
	{kind: "front", notes: frontNote},
	{kind: "freeze", notes: freezeNote},
	{kind: "rain", notes: rainNote},
	{kind: "wind", notes: windNote},
	{kind: "cold", notes: coldNote},
	{kind: "heat", notes: heatNote},
	{kind: "migration", notes: migrationNote},
	{kind: "chorus", notes: chorusNote},
	{kind: "wings", notes: wingsNote},
	{kind: "bask", notes: baskNote},
	{kind: "dusk", notes: duskNote},
}

// FieldNotes returns what is worth noting from now to the end of the hourly
// forecast, most pressing rule first and each rule's windows in time order, and
// an empty list on an ordinary stretch. A note about animals fires only when
// three gates open: the forecast meets its rule in those hours, a species under
// one of the rule's taxa was reported nearby, and that species' group is in
// season here or has three or more species in the list.
func FieldNotes(f Forecast, opts NoteOpts) []FieldNote {
	zone := opts.Zone
	if zone == nil {
		zone = time.UTC
	}
	c := noteCtx{f: f, opts: opts, zone: zone, hours: hourContexts(f, zone)}
	notes := []FieldNote{}
	for _, r := range noteRules {
		rc := c
		group := ""
		if slices.ContainsFunc(traits, func(tr trait) bool { return tr.Rule == r.kind }) {
			rc.nouns, group = activeNouns(r.kind, opts.Wildlife)
			if rc.nouns == "" {
				continue
			}
		}
		for _, n := range r.notes(rc) {
			n.Kind, n.Group = r.kind, group
			notes = append(notes, n)
		}
	}
	return notes
}

// frontNote reports a fall in pressure over the next twelve hours big enough to
// mean a front, from now until the low.
func frontNote(c noteCtx) []FieldNote {
	f := c.f
	now := f.Current.Time
	var start float64
	var first, low HourlyPoint
	for _, p := range f.Hourly {
		if p.PressureHPa <= 0 || p.Time.Before(now.Add(-time.Hour)) || p.Time.After(now.Add(12*time.Hour)) {
			continue
		}
		if start == 0 {
			start = p.PressureHPa
			first, low = p, p
			continue
		}
		if p.PressureHPa < low.PressureHPa {
			low = p
		}
	}
	drop := start - low.PressureHPa
	if start == 0 || drop < glassDropHPa {
		return nil
	}
	by := low.Time.In(c.zone).Format("3 PM")
	text := fmt.Sprintf("The glass falls %d millibars by %s. A front is on its way.", int(math.Round(drop)), by)
	if c.opts.Bonxie && drop >= hollowBonesDropHPa && rationDay("hollow bones", hollowBonesEvery, f) {
		text = fmt.Sprintf("The glass falls %d millibars by %s. I feel it in my hollow bones, "+
			"but the barometer saw it first.", int(math.Round(drop)), by)
	}
	return []FieldNote{{Title: "Falling glass", Text: text, Start: first.Time, End: low.Time.Add(time.Hour)}}
}

// freezeNote calls tomorrow morning's freeze the season's first when the record
// is long enough and holds none, from tonight's sunset to tomorrow's sunrise.
func freezeNote(c noteCtx) []FieldNote {
	f, h := c.f, c.opts.History
	if len(f.Daily) < 2 || len(h.Days) < freezeMinRecordDays {
		return nil
	}
	if f.Daily[0].LowC <= freezeC || f.Daily[1].LowC > freezeC {
		return nil
	}
	for _, d := range h.Days {
		if d.LowC <= freezeC {
			return nil
		}
	}
	return []FieldNote{{
		Title: "First freeze",
		Text: fmt.Sprintf("Down to %s by tomorrow morning, the first freeze in my notebook. "+
			"Bring in tender plants, and put out fresh water for the birds.", degrees(f.Daily[1].LowC, c.opts.Imperial)),
		Start: f.Daily[0].Sunset,
		End:   f.Daily[1].Sunrise,
	}}
}

// migrationNote reads tonight for night-flying migrants: a dry night with the
// wind behind them, south in spring and north in fall.
func migrationNote(c noteCtx) []FieldNote {
	f := c.f
	if f.Location.Lat < 0 {
		return nil
	}
	var from float64
	var heading, word string
	switch f.Current.Time.In(c.zone).Month() {
	case time.March, time.April, time.May:
		from, heading, word = 180, "northbound", "South"
	case time.August, time.September, time.October, time.November:
		from, heading, word = 0, "southbound", "North"
	default:
		return nil
	}
	night := tonight(f)
	if len(night) == 0 {
		return nil
	}
	var x, y, speed, rain float64
	for _, p := range night {
		if p.PrecipProb > migrationMaxRainPct {
			return nil
		}
		rad := float64(p.WindDirDeg) * math.Pi / 180
		x += math.Sin(rad) * p.WindKph
		y += math.Cos(rad) * p.WindKph
		speed += p.WindKph
		rain += p.PrecipMM
	}
	if rain > migrationMaxRainMM || speed/float64(len(night)) < migrationMinWindKph {
		return nil
	}
	mean := math.Mod(math.Atan2(x, y)*180/math.Pi+360, 360)
	if angleGap(mean, from) > tailwindSpreadDeg {
		return nil
	}
	return []FieldNote{{
		Title: "Migration tonight",
		Text: fmt.Sprintf("%s winds and a dry night ahead. Good conditions for %s migrants. "+
			"Porch light off if you can.", word, heading),
		Start: night[0].Time,
		End:   night[len(night)-1].Time.Add(time.Hour),
	}}
}

// chorusNote marks a calm, dry spring dawn and when the chorus starts.
func chorusNote(c noteCtx) []FieldNote {
	f := c.f
	if f.Location.Lat < 0 {
		return nil
	}
	switch f.Current.Time.In(c.zone).Month() {
	case time.March, time.April, time.May, time.June:
	default:
		return nil
	}
	var sunrise time.Time
	for _, d := range f.Daily {
		if d.Sunrise.After(f.Current.Time) {
			sunrise = d.Sunrise
			break
		}
	}
	if sunrise.IsZero() {
		return nil
	}
	var found bool
	for _, p := range f.Hourly {
		if p.Time.Before(sunrise.Add(-time.Hour)) || p.Time.After(sunrise.Add(time.Hour)) {
			continue
		}
		if p.WindKph > chorusMaxWindKph || p.PrecipProb > migrationMaxRainPct {
			return nil
		}
		found = true
	}
	if !found {
		return nil
	}
	start := sunrise.Add(-chorusLead)
	return []FieldNote{{
		Title: "Dawn chorus",
		Text: fmt.Sprintf("Calm and dry at first light. The chorus starts around %s, a fine morning "+
			"to listen.", start.In(c.zone).Format("3:04 PM")),
		Start: start,
		End:   sunrise.Add(time.Hour),
	}}
}

// hourCtx is one forecast hour with the light it falls in.
type hourCtx struct {
	HourlyPoint
	// Local is the start of the hour in the place's zone.
	Local time.Time
	// Sunrise is the sunrise on the hour's day, or zero when unknown.
	Sunrise time.Time
	// Sunset is the sunset on the hour's day, or zero when unknown.
	Sunset time.Time
}

// daylight reports whether the middle of the hour falls between sunrise and
// sunset.
func (h hourCtx) daylight() bool {
	mid := h.Time.Add(30 * time.Minute)
	return !h.Sunrise.IsZero() && !mid.Before(h.Sunrise) && mid.Before(h.Sunset)
}

// dry reports whether the hour holds no real rain and little chance of it.
func (h hourCtx) dry() bool {
	return h.PrecipMM <= birdDryMM && h.PrecipProb < birdDryProb
}

// frozenWords mark a condition that falls as snow, sleet, or ice.
var frozenWords = []string{"freezing", "sleet", "wintry", "hail", "snow", "flurries", "blizzard"}

// frozen reports whether the hour's weather is snow, sleet, or ice. Hail in a
// thunderstorm counts as the storm.
func (h hourCtx) frozen() bool {
	cond := strings.ToLower(h.Condition)
	return !strings.Contains(cond, "storm") &&
		slices.ContainsFunc(frozenWords, func(w string) bool { return strings.Contains(cond, w) })
}

// spell widens a run to every hour around it that is not dry.
func (c noteCtx) spell(run []hourCtx) []hourCtx {
	from := slices.IndexFunc(c.hours, func(h hourCtx) bool { return h.Time.Equal(run[0].Time) })
	to := from + len(run)
	for from > 0 && !c.hours[from-1].dry() {
		from--
	}
	for to < len(c.hours) && !c.hours[to].dry() {
		to++
	}
	return c.hours[from:to]
}

// hourContexts returns the forecast hours that have not yet ended, each with
// the sunrise and sunset of its own day in zone.
func hourContexts(f Forecast, zone *time.Location) []hourCtx {
	out := []hourCtx{}
	for _, p := range f.Hourly {
		if !p.Time.Add(time.Hour).After(f.Current.Time) {
			continue
		}
		h := hourCtx{HourlyPoint: p, Local: p.Time.In(zone)}
		y, m, d := h.Local.Date()
		for _, day := range f.Daily {
			if dy, dm, dd := day.Date.In(zone).Date(); dy == y && dm == m && dd == d {
				h.Sunrise, h.Sunset = day.Sunrise, day.Sunset
				break
			}
		}
		out = append(out, h)
	}
	return out
}

// eachRun finds each unbroken run of at least minHours hours that match, and
// builds a note for each with the run and the hours after it. A note with no title
// is left out.
func eachRun(c noteCtx, minHours int, match func(hourCtx) bool,
	build func(run, after []hourCtx) FieldNote) []FieldNote {
	out := []FieldNote{}
	for i := 0; i < len(c.hours); {
		if !match(c.hours[i]) {
			i++
			continue
		}
		j := i + 1
		for j < len(c.hours) && match(c.hours[j]) && c.hours[j].Time.Sub(c.hours[j-1].Time) == time.Hour {
			j++
		}
		if j-i >= minHours {
			if note := build(c.hours[i:j], c.hours[j:]); note.Title != "" {
				out = append(out, note)
			}
		}
		i = j
	}
	return out
}

// runNote is a note covering the whole run.
func runNote(title, text string, run []hourCtx) FieldNote {
	return FieldNote{Title: title, Text: text, Start: run[0].Time, End: run[len(run)-1].Time.Add(time.Hour)}
}

// span words the hours a run covers, like "from 11 AM to 3 PM".
func span(run []hourCtx, zone *time.Location) string {
	return fmt.Sprintf("from %s to %s", clock(run[0].Time, zone), clock(run[len(run)-1].Time.Add(time.Hour), zone))
}

// clock words a time on the hour as "3 PM", "noon", or "midnight", and any
// other time as "3:20 PM".
func clock(t time.Time, zone *time.Location) string {
	l := t.In(zone)
	switch {
	case l.Minute() != 0:
		return l.Format("3:04 PM")
	case l.Hour() == 12:
		return "noon"
	case l.Hour() == 0:
		return "midnight"
	}
	return l.Format("3 PM")
}

// activeNouns names the animals a rule may speak of: each trait row for the
// rule whose taxon has a species in the list, in a group that is active. It
// also returns the group of the first one. Both are empty when nothing passes.
func activeNouns(kind string, w *Wildlife) (string, string) {
	if w == nil {
		return "", ""
	}
	var nouns []string
	group := ""
	for _, tr := range traits {
		if tr.Rule != kind {
			continue
		}
		i := slices.IndexFunc(w.Groups, func(g WildlifeGroup) bool { return g.Key == tr.Group })
		if i < 0 || !w.Groups[i].Active() {
			continue
		}
		if !slices.ContainsFunc(w.Groups[i].Species, func(s Species) bool { return s.under(tr.TaxonID) }) {
			continue
		}
		if !slices.Contains(nouns, tr.Noun) {
			nouns = append(nouns, tr.Noun)
		}
		if group == "" {
			group = tr.Group
		}
	}
	return joinNouns(nouns), group
}

// joinNouns joins up to three plural nouns into a phrase that opens a
// sentence, like "Deer, foxes, and rabbits".
func joinNouns(nouns []string) string {
	nouns = nouns[:min(len(nouns), 3)]
	var s string
	switch len(nouns) {
	case 0:
		return ""
	case 1:
		s = nouns[0]
	case 2:
		s = nouns[0] + " and " + nouns[1]
	default:
		s = nouns[0] + ", " + nouns[1] + ", and " + nouns[2]
	}
	return strings.ToUpper(s[:1]) + s[1:]
}

// tonight returns the hours from the coming or current sunset to the next
// sunrise.
func tonight(f Forecast) []HourlyPoint {
	now := f.Current.Time
	var dusk, dawn time.Time
	for i, d := range f.Daily {
		if i+1 < len(f.Daily) && f.Daily[i+1].Sunrise.After(now) {
			dusk, dawn = d.Sunset, f.Daily[i+1].Sunrise
			break
		}
	}
	if dusk.IsZero() || dawn.IsZero() {
		return nil
	}
	if now.After(dusk) {
		dusk = now
	}
	var hours []HourlyPoint
	for _, p := range f.Hourly {
		if !p.Time.Before(dusk) && p.Time.Before(dawn) {
			hours = append(hours, p)
		}
	}
	return hours
}

// angleGap returns the smaller angle between two compass bearings.
func angleGap(a, b float64) float64 {
	d := math.Mod(math.Abs(a-b), 360)
	return math.Min(d, 360-d)
}

// rationDay reports whether today is the one day in every that a rationed line
// owns at this place, as rareFor does for the line bank.
func rationDay(key string, every int, f Forecast) bool {
	day := int(f.Current.Time.Unix() / 86400)
	h := fnv.New32a()
	_, _ = fmt.Fprintf(h, "%s|%.1f,%.1f", key, f.Location.Lat, f.Location.Lon)
	return (day+int(h.Sum32()%uint32(every)))%every == 0
}

// degrees formats a Celsius temperature in the chosen units.
func degrees(c float64, imperial bool) string {
	if imperial {
		return fmt.Sprintf("%d°", int(math.Round(c*1.8+32)))
	}
	return fmt.Sprintf("%d°", int(math.Round(c)))
}
