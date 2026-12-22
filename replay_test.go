package skua

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"os"
	"slices"
	"strings"
	"testing"
	"time"
)

// replayYear is the year of weather history the replay counts.
const replayYear = 2025

// replayPlace is a public sample place the replay reads.
type replayPlace struct {
	// Name is the place's name.
	Name string
	// Loc is the place's coordinate.
	Loc Location
}

// replayArchive is the Open-Meteo archive response: the forecast shape plus
// the place's zone name.
type replayArchive struct {
	openMeteoResponse
	// Timezone is the place's IANA zone.
	Timezone string `json:"timezone"`
}

// TestFiringRateReplay replays a year of hourly weather history for each
// sample place through the note engine and writes how many days each rule
// fires per month, assuming each group is present when the place's reports
// say it is in season. It reads the network, so it runs only when
// SKUA_REPLAY_OUT names the file to write.
func TestFiringRateReplay(t *testing.T) {
	out := os.Getenv("SKUA_REPLAY_OUT")
	if out == "" {
		t.Skip("set SKUA_REPLAY_OUT to replay a year of weather")
	}
	places := []replayPlace{
		{Name: "Tokyo", Loc: Location{Lat: 35.68, Lon: 139.69}},
		{Name: "Seattle", Loc: Location{Lat: 47.61, Lon: -122.33}},
		{Name: "London", Loc: Location{Lat: 51.51, Lon: -0.13}},
	}
	var b strings.Builder
	fmt.Fprintf(&b, "# Field note firing rates, %d\n\n", replayYear)
	b.WriteString("Each cell counts the days in the month a rule opens at least one note window that " +
		"starts that day. Weather is Open-Meteo archive hourly history. A group counts as present " +
		"in a month when this place's research grade iNaturalist reports put that month at or above " +
		"half an average month (the engine's season gate). Single-shot rules (front, freeze, " +
		"migration, chorus) are read as the app would read them at local midnight.\n\n")
	n := NewINaturalist()
	for _, p := range places {
		t.Logf("replaying %s", p.Name)
		seasons := map[string][]int{}
		for _, g := range wildlifeGroups {
			months, err := n.season(context.Background(), p.Loc, g.TaxonID)
			if err != nil {
				t.Fatalf("%s %s months: %v", p.Name, g.Key, err)
			}
			seasons[g.Key] = months
			time.Sleep(time.Second)
		}
		gated, open := replayPlaceCounts(t, p, seasons)
		replayTable(&b, p.Name, seasons, gated, open)
	}
	if err := os.WriteFile(out, []byte(b.String()), 0o600); err != nil {
		t.Fatalf("write: %v", err)
	}
}

// replayPlaceCounts fetches a place's year and counts firing days per rule and
// month, with the season gate and with every group present.
func replayPlaceCounts(t *testing.T, p replayPlace, seasons map[string][]int) (gated, open map[string][12]int) {
	t.Helper()
	q := url.Values{}
	q.Set("latitude", fmt.Sprint(p.Loc.Lat))
	q.Set("longitude", fmt.Sprint(p.Loc.Lon))
	q.Set("start_date", fmt.Sprintf("%d-10-01", replayYear-1))
	q.Set("end_date", fmt.Sprintf("%d-01-03", replayYear+1))
	q.Set("timeformat", "unixtime")
	q.Set("timezone", "auto")
	q.Set("hourly", "temperature_2m,precipitation,cloud_cover,wind_speed_10m,wind_gusts_10m,wind_direction_10m,surface_pressure,weather_code")
	q.Set("daily", "sunrise,sunset,temperature_2m_min,temperature_2m_max,precipitation_sum")
	resp, err := http.Get("https://archive-api.open-meteo.com/v1/archive?" + q.Encode())
	if err != nil {
		t.Fatalf("archive: %v", err)
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("archive status %d", resp.StatusCode)
	}
	var raw replayArchive
	if err := json.NewDecoder(resp.Body).Decode(&raw); err != nil {
		t.Fatalf("decode: %v", err)
	}
	zone, err := time.LoadLocation(raw.Timezone)
	if err != nil {
		t.Fatalf("zone %q: %v", raw.Timezone, err)
	}
	all := raw.normalize(p.Loc)
	gated, open = map[string][12]int{}, map[string][12]int{}
	for d := time.Date(replayYear, 1, 1, 0, 0, 0, 0, zone); d.Year() == replayYear; d = d.AddDate(0, 0, 1) {
		f, h := replayDay(all, d)
		for _, mode := range []struct {
			counts map[string][12]int
			gate   bool
		}{{counts: gated, gate: true}, {counts: open}} {
			w := replayWildlife(seasons, d.Month(), mode.gate)
			seen := map[string]bool{}
			for _, note := range FieldNotes(f, NoteOpts{History: h, Wildlife: w, Zone: zone}) {
				sy, sm, sd := note.Start.In(zone).Date()
				if sy == d.Year() && sm == d.Month() && sd == d.Day() && !seen[note.Kind] {
					seen[note.Kind] = true
					c := mode.counts[note.Kind]
					c[d.Month()-1]++
					mode.counts[note.Kind] = c
				}
			}
		}
	}
	return gated, open
}

// replayDay cuts the forecast the app would hold at local midnight on day d:
// two days of hours and three of days, and the sixty days before as history.
func replayDay(all Forecast, d time.Time) (Forecast, History) {
	f := Forecast{Location: all.Location, Current: Current{Time: d}}
	for _, p := range all.Hourly {
		if !p.Time.Before(d) && p.Time.Before(d.AddDate(0, 0, 2)) {
			f.Hourly = append(f.Hourly, p)
		}
	}
	var h History
	for _, day := range all.Daily {
		switch {
		case !day.Date.Before(d) && day.Date.Before(d.AddDate(0, 0, 3)):
			f.Daily = append(f.Daily, day)
		case day.Date.Before(d) && !day.Date.Before(d.AddDate(0, 0, -60)):
			h.Days = append(h.Days, HistoryDay{Date: day.Date, HighC: day.HighC, LowC: day.LowC})
		}
	}
	return f, h
}

// replayWildlife builds a list holding one species under every trait taxon of
// each group in season in month, or of every group when gate is false.
func replayWildlife(seasons map[string][]int, month time.Month, gate bool) *Wildlife {
	w := &Wildlife{}
	for _, g := range wildlifeGroups {
		if gate && !inSeason(seasons[g.Key], month) {
			continue
		}
		group := WildlifeGroup{Key: g.Key, InSeason: true}
		for _, tr := range traits {
			if tr.Group == g.Key {
				group.Species = append(group.Species, Species{TaxonID: tr.TaxonID, Group: g.Key})
			}
		}
		w.Groups = append(w.Groups, group)
	}
	return w
}

// replayTable writes one place's counts as Markdown tables.
func replayTable(b *strings.Builder, name string, seasons map[string][]int, gated, open map[string][12]int) {
	months := []string{"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"}
	fmt.Fprintf(b, "## %s\n\nIn season by reports here:\n\n", name)
	for _, g := range wildlifeGroups {
		var in []string
		for m := range 12 {
			if inSeason(seasons[g.Key], time.Month(m+1)) {
				in = append(in, months[m])
			}
		}
		total := 0
		for _, c := range seasons[g.Key] {
			total += c
		}
		fmt.Fprintf(b, "- %s (%d reports on record): %s\n", g.Label, total, strings.Join(in, ", "))
	}
	fmt.Fprintf(b, "\n| Rule      | %s | Year | Weather only |\n", strings.Join(months, " | "))
	fmt.Fprintf(b, "|-----------|%s------|--------------|\n", strings.Repeat("-----|", 12))
	for _, r := range noteRules {
		c, o := gated[r.kind], open[r.kind]
		cells := make([]string, 12)
		year, openYear := 0, 0
		for m := range 12 {
			cells[m] = fmt.Sprintf("%3d", c[m])
			year += c[m]
			openYear += o[m]
		}
		gatedRule := slices.ContainsFunc(traits, func(tr trait) bool { return tr.Rule == r.kind })
		weather := "same"
		if gatedRule {
			weather = fmt.Sprint(openYear)
		}
		fmt.Fprintf(b, "| %-9s | %s | %4d | %-12s |\n", r.kind, strings.Join(cells, " | "), year, weather)
	}
	b.WriteString("\n")
}
