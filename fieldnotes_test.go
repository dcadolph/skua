package skua

import (
	"fmt"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
)

// notesZone is the zone the field note tests speak times in.
var notesZone = time.FixedZone("CDT", -5*3600) //nolint:gochecknoglobals // Not modified, simplifies testing.

// notesForecast builds a forecast at now with two days of sun times, sunrise at
// 7 AM and sunset at 8 PM, and 36 mild, calm, clear, dry hours, each shaped by
// hour.
func notesForecast(now time.Time, lat float64, hour func(i int, p *HourlyPoint)) Forecast {
	day := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, notesZone)
	f := Forecast{
		Location: Location{Lat: lat, Lon: -97.7},
		Current:  Current{Time: now},
		Daily: []DailyPoint{
			{Date: day, Sunrise: day.Add(7 * time.Hour), Sunset: day.Add(20 * time.Hour), LowC: 10},
			{Date: day.Add(24 * time.Hour), Sunrise: day.Add(31 * time.Hour), Sunset: day.Add(44 * time.Hour), LowC: 10},
		},
	}
	for i := 0; i < 36; i++ {
		p := HourlyPoint{Time: now.Add(time.Duration(i) * time.Hour), TempC: 15, WindKph: 8, PressureHPa: 1015}
		if hour != nil {
			hour(i, &p)
		}
		f.Hourly = append(f.Hourly, p)
	}
	return f
}

// notesHistory builds a record of days with the given low.
func notesHistory(days int, lowC float64) History {
	var h History
	for i := 0; i < days; i++ {
		h.Days = append(h.Days, HistoryDay{LowC: lowC})
	}
	return h
}

// testGroup builds a group with one species under each of the taxa.
func testGroup(key string, inSeason bool, taxa ...int) WildlifeGroup {
	g := WildlifeGroup{Key: key, InSeason: inSeason}
	for i, id := range taxa {
		g.Species = append(g.Species, Species{TaxonID: 1000 + i, Group: key, AncestorIDs: []int{id}})
	}
	return g
}

// testWildlife builds a report list from groups.
func testWildlife(groups ...WildlifeGroup) *Wildlife {
	return &Wildlife{Groups: groups}
}

// notesBirds is a list with enough birds to count as active.
var notesBirds = testWildlife(testGroup("birds", false, 3, 3, 3)) //nolint:gochecknoglobals // Not modified.

// noteKinds returns the kinds of notes in order.
func noteKinds(notes []FieldNote) []string {
	kinds := []string{}
	for _, n := range notes {
		kinds = append(kinds, n.Kind)
	}
	return kinds
}

// TestFieldNotes checks each weather and bird note fires on its weather and
// stays quiet otherwise.
func TestFieldNotes(t *testing.T) {
	t.Parallel()
	april := time.Date(2026, 4, 20, 15, 0, 0, 0, notesZone)
	july := time.Date(2026, 7, 20, 15, 0, 0, 0, notesZone)
	october := time.Date(2026, 10, 20, 15, 0, 0, 0, notesZone)
	south := func(_ int, p *HourlyPoint) { p.WindDirDeg = 190; p.WindKph = 20 }
	north := func(_ int, p *HourlyPoint) { p.WindDirDeg = 350; p.WindKph = 20 }
	tomorrowFreeze := func() Forecast {
		f := notesForecast(july, 30, nil)
		f.Daily[1].LowC = -2
		return f
	}
	tests := []struct {
		Forecast  Forecast
		History   History
		Wildlife  *Wildlife
		WantKinds []string
		WantText  string
		WantStart time.Time
		WantEnd   time.Time
	}{{ // Test 0: An ordinary summer day has no notes.
		Forecast: notesForecast(july, 30, nil), Wildlife: notesBirds, WantKinds: []string{},
	}, { // Test 1: South winds on a dry spring night mean migration, and a calm dawn a chorus.
		Forecast: notesForecast(april, 30, func(i int, p *HourlyPoint) {
			south(i, p)
			if i >= 14 {
				p.WindKph = 6
			}
		}),
		Wildlife:  notesBirds,
		WantKinds: []string{"migration", "chorus"},
		WantText:  "South winds and a dry night ahead. Good conditions for northbound migrants. Porch light off if you can.",
		WantStart: time.Date(2026, 4, 20, 20, 0, 0, 0, notesZone),
		WantEnd:   time.Date(2026, 4, 21, 7, 0, 0, 0, notesZone),
	}, { // Test 2: North winds in fall mean southbound migrants.
		Forecast:  notesForecast(october, 30, north),
		Wildlife:  notesBirds,
		WantKinds: []string{"migration"},
		WantText:  "North winds and a dry night ahead. Good conditions for southbound migrants. Porch light off if you can.",
	}, { // Test 3: A headwind is no migration night.
		Forecast: notesForecast(october, 30, south), Wildlife: notesBirds, WantKinds: []string{},
	}, { // Test 4: Rain grounds the migrants.
		Forecast: notesForecast(october, 30, func(i int, p *HourlyPoint) {
			north(i, p)
			p.PrecipProb = 70
		}),
		Wildlife:  notesBirds,
		WantKinds: []string{},
	}, { // Test 5: The southern hemisphere is not read.
		Forecast: notesForecast(october, -30, north), Wildlife: notesBirds, WantKinds: []string{},
	}, { // Test 6: With no reports, a migration night stays quiet.
		Forecast: notesForecast(october, 30, north), WantKinds: []string{},
	}, { // Test 7: A falling glass means a front, from now until the low.
		Forecast: notesForecast(july, 30, func(i int, p *HourlyPoint) {
			p.PressureHPa = 1015 - float64(min(i, 6))
		}),
		WantKinds: []string{"front"},
		WantText:  "The glass falls 6 millibars by 9 PM. A front is on its way.",
		WantStart: july,
		WantEnd:   july.Add(7 * time.Hour),
	}, { // Test 8: A small fall is not a front.
		Forecast: notesForecast(july, 30, func(i int, p *HourlyPoint) {
			p.PressureHPa = 1015 - float64(min(i, 2))
		}),
		WantKinds: []string{},
	}, { // Test 9: Tomorrow's freeze is the first in a mild record, from sunset to sunrise.
		Forecast:  tomorrowFreeze(),
		History:   notesHistory(60, 5),
		WantKinds: []string{"freeze"},
		WantText:  "Down to -2° by tomorrow morning, the first freeze in my notebook. Bring in tender plants, and put out fresh water for the birds.",
		WantStart: time.Date(2026, 7, 20, 20, 0, 0, 0, notesZone),
		WantEnd:   time.Date(2026, 7, 21, 7, 0, 0, 0, notesZone),
	}, { // Test 10: A freeze already in the record is not the first.
		Forecast: tomorrowFreeze(), History: notesHistory(60, -1), WantKinds: []string{},
	}, { // Test 11: A short record cannot call a first freeze.
		Forecast: tomorrowFreeze(), History: notesHistory(10, 5), WantKinds: []string{},
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			got := FieldNotes(test.Forecast, NoteOpts{History: test.History, Wildlife: test.Wildlife, Zone: notesZone})
			if diff := cmp.Diff(test.WantKinds, noteKinds(got)); diff != "" {
				t.Fatalf("kinds mismatch (-want +got):\n%s", diff)
			}
			if test.WantText != "" {
				if diff := cmp.Diff(test.WantText, got[0].Text); diff != "" {
					t.Errorf("text mismatch (-want +got):\n%s", diff)
				}
			}
			if !test.WantStart.IsZero() {
				if !got[0].Start.Equal(test.WantStart) || !got[0].End.Equal(test.WantEnd) {
					t.Errorf("window %v to %v, want %v to %v", got[0].Start, got[0].End, test.WantStart, test.WantEnd)
				}
			}
		})
	}
}

// TestBirdNotes checks the bird rules folded in from the old bird hint: each
// fires over its own hours, and only when birds are reported and active.
func TestBirdNotes(t *testing.T) {
	t.Parallel()
	december := time.Date(2026, 12, 7, 9, 0, 0, 0, notesZone)
	july := time.Date(2026, 7, 20, 9, 0, 0, 0, notesZone)
	rainFor := func(hours int) func(int, *HourlyPoint) {
		return func(i int, p *HourlyPoint) {
			if i < hours {
				p.PrecipMM, p.PrecipProb = 2, 90
			}
		}
	}
	fallFor := func(conditions ...string) func(int, *HourlyPoint) {
		return func(i int, p *HourlyPoint) {
			if i < len(conditions) {
				p.Condition, p.PrecipMM, p.PrecipProb = conditions[i], 2, 90
			}
		}
	}
	tests := []struct {
		Forecast  Forecast
		Wildlife  *Wildlife
		WantKinds []string
		WantGroup string
		WantText  string
		WantStart time.Time
		WantEnd   time.Time
	}{{ // Test 0: Rain that stops names the first dry hour and runs through it.
		Forecast: notesForecast(december, 30, rainFor(3)), Wildlife: notesBirds,
		WantKinds: []string{"rain"}, WantGroup: "birds",
		WantText:  "Rain until noon. Birds tend to come out to feed in the first dry hour after it.",
		WantStart: december, WantEnd: december.Add(4 * time.Hour),
	}, { // Test 1: Rain with no dry hour in sight points to cover.
		Forecast: notesForecast(december, 30, rainFor(36)), Wildlife: notesBirds,
		WantKinds: []string{"rain"},
		WantText:  "Birds sit tight in steady rain. Look under thick cover and along sheltered edges.",
		WantStart: december, WantEnd: december.Add(36 * time.Hour),
	}, { // Test 2: A one hour shower is no note.
		Forecast: notesForecast(december, 30, rainFor(1)), Wildlife: notesBirds, WantKinds: []string{},
	}, { // Test 3: Strong wind by day, not by night.
		Forecast: notesForecast(december, 30, func(i int, p *HourlyPoint) {
			if i < 3 || i > 12 {
				p.WindKph = 40
			}
		}),
		Wildlife: notesBirds, WantKinds: []string{"wind", "wind"},
		WantText: "Windy from 9 AM to noon. Wind keeps small birds low, so look on the sheltered side of " +
			"hedges and tree lines.",
	}, { // Test 4: Gusts alone count as a windy day.
		Forecast: notesForecast(december, 30, func(i int, p *HourlyPoint) {
			if i < 3 {
				p.WindGustKph = 55
			}
		}),
		Wildlife: notesBirds, WantKinds: []string{"wind"},
	}, { // Test 5: A freezing day.
		Forecast: notesForecast(december, 30, func(_ int, p *HourlyPoint) { p.TempC = -3 }),
		Wildlife: notesBirds, WantKinds: []string{"cold", "cold"},
		WantText: "Below freezing from 9 AM to 8 PM. In a freeze, open water and feeders draw the most " +
			"birds, and fresh water helps them most.",
	}, { // Test 6: A hot afternoon.
		Forecast: notesForecast(july, 30, func(i int, p *HourlyPoint) {
			if i >= 5 && i <= 7 {
				p.TempC = 35
			}
		}),
		Wildlife: notesBirds, WantKinds: []string{"heat"},
		WantText: "Hot from 2 PM to 5 PM. Birds go quiet in the heat of the day. The first two hours " +
			"after sunrise are the busy ones, and water draws them at dusk.",
	}, { // Test 7: No reports keeps the bird notes quiet.
		Forecast: notesForecast(december, 30, rainFor(3)), WantKinds: []string{},
	}, { // Test 8: Two birds out of season are not enough.
		Forecast: notesForecast(december, 30, rainFor(3)),
		Wildlife: testWildlife(testGroup("birds", false, 3, 3)), WantKinds: []string{},
	}, { // Test 9: Two birds in season are.
		Forecast: notesForecast(december, 30, rainFor(3)),
		Wildlife: testWildlife(testGroup("birds", true, 3, 3)), WantKinds: []string{"rain"},
	}, { // Test 10: One sleet hour among the rain leaves the note out.
		Forecast: notesForecast(december, 30, fallFor("Rain", "Sleet", "Rain")), Wildlife: notesBirds,
		WantKinds: []string{},
	}, { // Test 11: Light snow after the rain, before it is dry, leaves it out too.
		Forecast: notesForecast(december, 30, func(i int, p *HourlyPoint) {
			rainFor(3)(i, p)
			if i == 3 {
				p.Condition, p.PrecipMM, p.PrecipProb = "Light snow", 0.3, 60
			}
		}),
		Wildlife: notesBirds, WantKinds: []string{},
	}, { // Test 12: Freezing rain with no dry hour in sight gets no note either.
		Forecast: notesForecast(december, 30, func(i int, p *HourlyPoint) {
			rainFor(36)(i, p)
			p.Condition = "Freezing Rain"
		}),
		Wildlife: notesBirds, WantKinds: []string{},
	}, { // Test 13: A storm with hail is still a storm.
		Forecast: notesForecast(december, 30, fallFor("Heavy Rain", "Thunderstorm with hail", "Rain")),
		Wildlife: notesBirds, WantKinds: []string{"rain"},
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			got := FieldNotes(test.Forecast, NoteOpts{Wildlife: test.Wildlife, Zone: notesZone})
			if diff := cmp.Diff(test.WantKinds, noteKinds(got)); diff != "" {
				t.Fatalf("kinds mismatch (-want +got):\n%s", diff)
			}
			if len(got) == 0 {
				return
			}
			if test.WantGroup != "" && got[0].Group != test.WantGroup {
				t.Errorf("group = %q, want %q", got[0].Group, test.WantGroup)
			}
			if test.WantText != "" {
				if diff := cmp.Diff(test.WantText, got[0].Text); diff != "" {
					t.Errorf("text mismatch (-want +got):\n%s", diff)
				}
			}
			if !test.WantStart.IsZero() {
				if !got[0].Start.Equal(test.WantStart) || !got[0].End.Equal(test.WantEnd) {
					t.Errorf("window %v to %v, want %v to %v", got[0].Start, got[0].End, test.WantStart, test.WantEnd)
				}
			}
		})
	}
}

// TestWildlifeNotes checks the trait rules and their three gates: the
// weather, a species under the rule's taxa, and an active group.
func TestWildlifeNotes(t *testing.T) {
	t.Parallel()
	midnight := time.Date(2026, 7, 20, 0, 0, 0, 0, notesZone)
	butterfly, dragonfly, turtle, lizard, deer, fox, squirrel := 47224, 47792, 39532, 85552, 42158, 42054, 46017
	tests := []struct {
		Forecast  Forecast
		Wildlife  *Wildlife
		WantKinds []string
		WantGroup string
		WantText  string
		WantStart time.Time
		WantEnd   time.Time
	}{{ // Test 0: Butterflies in season on a warm, bright, still day, each day.
		Forecast:  notesForecast(midnight, 30, nil),
		Wildlife:  testWildlife(testGroup("butterflies", true, butterfly)),
		WantKinds: []string{"wings", "wings"}, WantGroup: "butterflies",
		WantText: "Warm, bright, and still from 10 AM to 4 PM. Butterflies tend to be on the wing in " +
			"weather like this, and a sunny, sheltered edge is a fine place to watch.",
		WantStart: midnight.Add(10 * time.Hour), WantEnd: midnight.Add(16 * time.Hour),
	}, { // Test 1: Butterflies and dragonflies share the line.
		Forecast: notesForecast(midnight, 30, nil),
		Wildlife: testWildlife(testGroup("butterflies", true, butterfly),
			testGroup("dragonflies", false, dragonfly, dragonfly, dragonfly)),
		WantKinds: []string{"wings", "wings"},
		WantText: "Warm, bright, and still from 10 AM to 4 PM. Butterflies and dragonflies tend to be on " +
			"the wing in weather like this, and a sunny, sheltered edge is a fine place to watch.",
	}, { // Test 2: One butterfly out of season is not enough.
		Forecast:  notesForecast(midnight, 30, nil),
		Wildlife:  testWildlife(testGroup("butterflies", false, butterfly)),
		WantKinds: []string{},
	}, { // Test 3: Three butterflies out of season are.
		Forecast:  notesForecast(midnight, 30, nil),
		Wildlife:  testWildlife(testGroup("butterflies", false, butterfly, butterfly, butterfly)),
		WantKinds: []string{"wings", "wings"},
	}, { // Test 4: Cloud and cool air keep butterflies down.
		Forecast: notesForecast(midnight, 30, func(_ int, p *HourlyPoint) {
			p.TempC, p.CloudCover = 14, 90
		}),
		Wildlife:  testWildlife(testGroup("butterflies", true, butterfly)),
		WantKinds: []string{},
	}, { // Test 5: Turtles and lizards bask on mild, sunny mornings.
		Forecast:  notesForecast(midnight, 30, nil),
		Wildlife:  testWildlife(testGroup("reptiles", true, turtle, lizard)),
		WantKinds: []string{"bask", "bask"}, WantGroup: "reptiles",
		WantText: "Mild sun from 8 AM to noon. Turtles and lizards often bask on mornings like this. " +
			"Sunny logs and banks are worth a look, from a respectful distance.",
		WantStart: midnight.Add(8 * time.Hour), WantEnd: midnight.Add(12 * time.Hour),
	}, { // Test 6: Snakes alone get no basking line.
		Forecast:  notesForecast(midnight, 30, nil),
		Wildlife:  testWildlife(testGroup("reptiles", true, 85553, 85553, 85553)),
		WantKinds: []string{},
	}, { // Test 7: Deer and foxes at a calm, dry dusk.
		Forecast:  notesForecast(midnight, 30, nil),
		Wildlife:  testWildlife(testGroup("mammals", false, deer, fox, squirrel)),
		WantKinds: []string{"dusk"}, WantGroup: "mammals",
		WantText: "A calm, dry evening, with sunset at 8 PM. Deer and foxes tend to step out around dusk. " +
			"Watch quietly, and give them room.",
		WantStart: midnight.Add(19 * time.Hour), WantEnd: midnight.Add(21 * time.Hour),
	}, { // Test 8: Squirrels make no dusk line, however many there are.
		Forecast:  notesForecast(midnight, 30, nil),
		Wildlife:  testWildlife(testGroup("mammals", true, squirrel, squirrel, squirrel)),
		WantKinds: []string{},
	}, { // Test 9: Rain at dusk keeps the note quiet.
		Forecast: notesForecast(midnight, 30, func(i int, p *HourlyPoint) {
			if i >= 18 && i <= 21 {
				p.PrecipMM, p.PrecipProb = 1, 80
			}
		}),
		Wildlife:  testWildlife(testGroup("birds", false, 3, 3, 3), testGroup("mammals", true, deer)),
		WantKinds: []string{"rain"},
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			got := FieldNotes(test.Forecast, NoteOpts{Wildlife: test.Wildlife, Zone: notesZone})
			if diff := cmp.Diff(test.WantKinds, noteKinds(got)); diff != "" {
				t.Fatalf("kinds mismatch (-want +got):\n%s", diff)
			}
			if len(got) == 0 {
				return
			}
			if test.WantGroup != "" && got[0].Group != test.WantGroup {
				t.Errorf("group = %q, want %q", got[0].Group, test.WantGroup)
			}
			if test.WantText != "" {
				if diff := cmp.Diff(test.WantText, got[0].Text); diff != "" {
					t.Errorf("text mismatch (-want +got):\n%s", diff)
				}
			}
			if !test.WantStart.IsZero() {
				if !got[0].Start.Equal(test.WantStart) || !got[0].End.Equal(test.WantEnd) {
					t.Errorf("window %v to %v, want %v to %v", got[0].Start, got[0].End, test.WantStart, test.WantEnd)
				}
			}
		})
	}
}

// TestHourRules checks the edges of each wildlife rule's hourly weather.
func TestHourRules(t *testing.T) {
	t.Parallel()
	day := time.Date(2026, 7, 20, 0, 0, 0, 0, notesZone)
	at := func(hour int, temp float64, cloud int, wind float64) hourCtx {
		tm := day.Add(time.Duration(hour) * time.Hour)
		return hourCtx{
			HourlyPoint: HourlyPoint{Time: tm, TempC: temp, CloudCover: cloud, WindKph: wind},
			Local:       tm, Sunrise: day.Add(7 * time.Hour), Sunset: day.Add(20 * time.Hour),
		}
	}
	tests := []struct {
		Rule       func(hourCtx) bool
		Hour       hourCtx
		WantResult bool
	}{
		{Rule: wingsHour, Hour: at(12, 17, 70, 10), WantResult: true},  // Test 0: Warm and bright enough.
		{Rule: wingsHour, Hour: at(12, 16, 50, 10), WantResult: false}, // Test 1: Mild needs more sun.
		{Rule: wingsHour, Hour: at(12, 13, 40, 10), WantResult: true},  // Test 2: Mild in good sun.
		{Rule: wingsHour, Hour: at(12, 25, 0, 20), WantResult: false},  // Test 3: Too windy to read as still.
		{Rule: wingsHour, Hour: at(9, 25, 0, 5), WantResult: false},    // Test 4: Before the counting hours.
		{Rule: wingsHour, Hour: at(15, 25, 0, 5), WantResult: true},    // Test 5: The last counting hour.
		{Rule: baskHour, Hour: at(7, 15, 0, 5), WantResult: false},     // Test 6: The sun just up.
		{Rule: baskHour, Hour: at(8, 15, 0, 5), WantResult: true},      // Test 7: An hour after sunrise.
		{Rule: baskHour, Hour: at(12, 15, 0, 5), WantResult: false},    // Test 8: Past the morning.
		{Rule: baskHour, Hour: at(9, 9, 0, 5), WantResult: false},      // Test 9: Too cold.
		{Rule: baskHour, Hour: at(9, 25, 0, 5), WantResult: false},     // Test 10: Too hot.
		{Rule: baskHour, Hour: at(9, 15, 50, 5), WantResult: false},    // Test 11: Too cloudy.
		{Rule: duskHour, Hour: at(18, 15, 0, 5), WantResult: false},    // Test 12: Before the dusk window.
		{Rule: duskHour, Hour: at(19, 15, 0, 5), WantResult: true},     // Test 13: The hour before sunset.
		{Rule: duskHour, Hour: at(20, 15, 0, 5), WantResult: true},     // Test 14: The hour after.
		{Rule: duskHour, Hour: at(21, 15, 0, 5), WantResult: false},    // Test 15: Night.
		{Rule: duskHour, Hour: at(19, 15, 0, 30), WantResult: false},   // Test 16: Too windy.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantResult, test.Rule(test.Hour)); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestJoinNouns checks the phrase that opens a note.
func TestJoinNouns(t *testing.T) {
	t.Parallel()
	tests := []struct {
		In         []string
		WantResult string
	}{
		{In: nil, WantResult: ""},                                                          // Test 0: None.
		{In: []string{"deer"}, WantResult: "Deer"},                                         // Test 1: One.
		{In: []string{"deer", "foxes"}, WantResult: "Deer and foxes"},                      // Test 2: Two.
		{In: []string{"deer", "foxes", "badgers"}, WantResult: "Deer, foxes, and badgers"}, // Test 3: Three.
		{In: []string{"a", "b", "c", "d"}, WantResult: "A, b, and c"},                      // Test 4: At most three.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantResult, joinNouns(test.In)); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestClock checks how times are spoken.
func TestClock(t *testing.T) {
	t.Parallel()
	day := time.Date(2026, 7, 20, 0, 0, 0, 0, notesZone)
	tests := []struct {
		In         time.Time
		WantResult string
	}{
		{In: day.Add(15 * time.Hour), WantResult: "3 PM"},                   // Test 0: On the hour.
		{In: day.Add(12 * time.Hour), WantResult: "noon"},                   // Test 1: Noon.
		{In: day, WantResult: "midnight"},                                   // Test 2: Midnight.
		{In: day.Add(16*time.Hour + 21*time.Minute), WantResult: "4:21 PM"}, // Test 3: Off the hour.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantResult, clock(test.In, notesZone)); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestHollowBones swaps in the rationed line only for Bonxie, on a big drop, on
// its day.
func TestHollowBones(t *testing.T) {
	t.Parallel()
	start := time.Date(2026, 7, 1, 15, 0, 0, 0, notesZone)
	var bones, plain int
	for d := 0; d < hollowBonesEvery; d++ {
		f := notesForecast(start.AddDate(0, 0, d), 30, func(i int, p *HourlyPoint) {
			p.PressureHPa = 1015 - float64(min(i, 8))
		})
		for _, bonxie := range []bool{true, false} {
			notes := FieldNotes(f, NoteOpts{Bonxie: bonxie, Zone: notesZone})
			if len(notes) != 1 {
				t.Fatalf("day %d: got %d notes, want 1", d, len(notes))
			}
			if notes[0].Text != "The glass falls 8 millibars by 11 PM. A front is on its way." {
				if !bonxie {
					plain++
				}
				bones++
			}
		}
	}
	if bones != 1 || plain != 0 {
		t.Errorf("hollow bones on %d days (%d without Bonxie), want 1 and 0", bones, plain)
	}
}

// TestAngleGap measures the short way round the compass.
func TestAngleGap(t *testing.T) {
	t.Parallel()
	tests := []struct {
		A, B    float64
		WantGap float64
	}{
		{A: 350, B: 10, WantGap: 20},  // Test 0: Across north.
		{A: 180, B: 0, WantGap: 180},  // Test 1: Opposite.
		{A: 200, B: 180, WantGap: 20}, // Test 2: Near south.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantGap, angleGap(test.A, test.B)); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}
