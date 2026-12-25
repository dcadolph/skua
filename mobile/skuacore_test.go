package skuacore

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"testing"
	"time"

	"github.com/dcadolph/skua"
)

// TestCommit checks that the core reports the commit without its mark. It sets a
// package variable, so it does not run in parallel.
func TestCommit(t *testing.T) {
	t.Cleanup(func() { commit = "" })
	tests := []struct {
		In         string
		WantResult string
	}{{ // Test 0: A stamped build.
		In: commitMark + "f1b3313", WantResult: "f1b3313",
	}, { // Test 1: A build with no stamp.
		In: "", WantResult: "",
	}}
	for testNum, test := range tests {
		commit = test.In
		if got := Commit(); got != test.WantResult {
			t.Errorf("test %d: got %q, want %q", testNum, got, test.WantResult)
		}
	}
}

// testForecastJSON encodes a forecast with the given condition and precipitation.
func testForecastJSON(t *testing.T, condition string, precipMM float64, isDay bool) string {
	t.Helper()
	fc := skua.Forecast{
		Source:   "test",
		Location: skua.Location{Lat: 30.27, Lon: -97.74},
		Current: skua.Current{
			Time:          time.Date(2026, 10, 19, 15, 0, 0, 0, time.UTC),
			Condition:     condition,
			TempC:         18,
			ApparentTempC: 18,
			PrecipMM:      precipMM,
			IsDay:         isDay,
		},
	}
	b, err := json.Marshal(fc)
	if err != nil {
		t.Fatalf("marshal forecast: %v", err)
	}
	return string(b)
}

// testClearLines returns every clear-sky line the bank can say at the level.
func testClearLines(t *testing.T, level string) []string {
	t.Helper()
	var lines []string
	for _, day := range []bool{true, false} {
		for _, cond := range []string{"Clear", "Clear sky"} {
			var fc skua.Forecast
			if err := json.Unmarshal([]byte(testForecastJSON(t, cond, 0, day)), &fc); err != nil {
				t.Fatalf("unmarshal forecast: %v", err)
			}
			// Vary the date so every line in the bank is reached.
			for d := range 60 {
				fc.Current.Time = fc.Current.Time.AddDate(0, 0, d)
				v, err := skua.NewTemplateVoicer().Speak(context.Background(), fc,
					skua.VoiceOpts{Level: skua.ParseVoiceLevel(level), Imperial: true})
				if err != nil {
					t.Fatalf("speak: %v", err)
				}
				lines = append(lines, v.Line)
			}
		}
	}
	return lines
}

func TestVoiceSpeaksFromForecast(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Level         string
		Condition     string
		PrecipMM      float64
		WantClearLine bool
	}{
		{ // Test 0: Heavy rain at bonxie level is not a clear-sky line.
			Level: "bonxie", Condition: "Heavy Rain", PrecipMM: 4, WantClearLine: false,
		},
		{ // Test 1: Heavy rain at plain level is not a clear-sky line.
			Level: "plain", Condition: "Heavy Rain", PrecipMM: 4, WantClearLine: false,
		},
		{ // Test 2: Clear sky speaks from the clear bank.
			Level: "bonxie", Condition: "Clear", PrecipMM: 0, WantClearLine: true,
		},
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			out, err := Voice(testForecastJSON(t, test.Condition, test.PrecipMM, true), "", "",
				test.Level, "imperial", "", "", 0)
			if err != nil {
				t.Fatalf("Voice: %v", err)
			}
			var got skua.Voice
			if err := json.Unmarshal([]byte(out), &got); err != nil {
				t.Fatalf("unmarshal voice: %v", err)
			}
			if got.Line == "" {
				t.Fatal("empty line")
			}
			isClear := slices.Contains(testClearLines(t, test.Level), got.Line)
			if isClear != test.WantClearLine {
				t.Errorf("line %q: from clear bank = %v, want %v", got.Line, isClear, test.WantClearLine)
			}
		})
	}
}

func TestVoiceBadJSON(t *testing.T) {
	t.Parallel()
	good := testForecastJSON(t, "Clear", 0, true)
	tests := []struct {
		Run  func() (string, error)
		Want error
	}{
		{ // Test 0: Voice rejects malformed JSON.
			Run:  func() (string, error) { return Voice("{nope", "", "", "bonxie", "metric", "", "", 0) },
			Want: skua.ErrProvider,
		},
		{ // Test 1: Voice rejects a malformed previous forecast.
			Run:  func() (string, error) { return Voice(good, "{nope", "", "bonxie", "metric", "", "", 0) },
			Want: skua.ErrProvider,
		},
		{ // Test 2: Voice rejects malformed history.
			Run:  func() (string, error) { return Voice(good, "", "{nope", "bonxie", "metric", "", "", 0) },
			Want: skua.ErrProvider,
		},
		{ // Test 3: Changes rejects a malformed previous forecast.
			Run:  func() (string, error) { return Changes(good, "{nope") },
			Want: skua.ErrProvider,
		},
		{ // Test 4: Correction rejects a malformed earlier forecast.
			Run:  func() (string, error) { return Correction(good, "{nope", "the 7 AM forecast", "metric") },
			Want: skua.ErrProvider,
		},
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if _, err := test.Run(); !errors.Is(err, test.Want) {
				t.Errorf("error = %v, want %v", err, test.Want)
			}
		})
	}
}

// TestChangesNoPrevious returns an empty list when there is nothing to compare.
func TestChangesNoPrevious(t *testing.T) {
	t.Parallel()
	got, err := Changes(testForecastJSON(t, "Clear", 0, true), "")
	if err != nil {
		t.Fatalf("Changes: %v", err)
	}
	if got != "[]" {
		t.Errorf("Changes = %q, want []", got)
	}
}

// TestCorrectionQuiet says nothing with no earlier forecast or when nothing moved.
func TestCorrectionQuiet(t *testing.T) {
	t.Parallel()
	good := testForecastJSON(t, "Clear", 0, true)
	for testNum, earlier := range []string{"", good} {
		got, err := Correction(good, earlier, "the 7 AM forecast", "imperial")
		if err != nil {
			t.Fatalf("test %d: Correction: %v", testNum, err)
		}
		if got != "" {
			t.Errorf("test %d: Correction = %q, want empty", testNum, got)
		}
	}
}

// TestWarningVoice speaks the first warning at the given offset and stays quiet
// without one.
func TestWarningVoice(t *testing.T) {
	t.Parallel()
	tests := []struct {
		AlertsJSON string
		Offset     int
		WantLine   string
		Want       error
	}{{ // Test 0: A warning is spoken at the offset.
		AlertsJSON: `{"alerts":[{"event":"Tornado Warning","ends":"2026-12-04T18:30:00Z",` +
			`"instruction":"Take cover now. Move to a basement."}]}`,
		Offset:   -6 * 3600,
		WantLine: "Tornado warning until 12:30 PM. Take cover now.",
	}, { // Test 1: No warning speaks nothing.
		AlertsJSON: `{"alerts":[{"event":"Wind Advisory"}]}`,
	}, { // Test 2: Malformed JSON is rejected.
		AlertsJSON: "{nope",
		Want:       skua.ErrProvider,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			out, err := WarningVoice(test.AlertsJSON, test.Offset)
			if !errors.Is(err, test.Want) {
				t.Fatalf("err = %v, want %v", err, test.Want)
			}
			var got skua.Voice
			if out != "" {
				if err := json.Unmarshal([]byte(out), &got); err != nil {
					t.Fatalf("decode: %v", err)
				}
			}
			if got.Line != test.WantLine {
				t.Errorf("line = %q, want %q", got.Line, test.WantLine)
			}
		})
	}
}

// TestFieldNotes returns a list, empty on an ordinary day, and rejects bad JSON.
func TestFieldNotes(t *testing.T) {
	t.Parallel()
	good := testForecastJSON(t, "Clear", 0, true)
	tests := []struct {
		ForecastJSON string
		HistoryJSON  string
		WildlifeJSON string
		WantOut      string
		Want         error
	}{{ // Test 0: An ordinary day has an empty list.
		ForecastJSON: good, WantOut: "[]",
	}, { // Test 1: A malformed forecast is rejected.
		ForecastJSON: "{nope", Want: skua.ErrProvider,
	}, { // Test 2: A malformed history is rejected.
		ForecastJSON: good, HistoryJSON: "{nope", Want: skua.ErrProvider,
	}, { // Test 3: Malformed wildlife is rejected.
		ForecastJSON: good, WildlifeJSON: "{nope", Want: skua.ErrProvider,
	}, { // Test 4: Wildlife with nothing to note still gives an empty list.
		ForecastJSON: good, WildlifeJSON: `{"groups":[],"radiusKm":25}`, WantOut: "[]",
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			out, err := FieldNotes(test.ForecastJSON, test.HistoryJSON, test.WildlifeJSON, "bonxie", "metric", -6*3600)
			if !errors.Is(err, test.Want) {
				t.Fatalf("err = %v, want %v", err, test.Want)
			}
			if out != test.WantOut {
				t.Errorf("out = %q, want %q", out, test.WantOut)
			}
		})
	}
}

// TestWildlifeBadDate checks a malformed date is refused before any fetch.
func TestWildlifeBadDate(t *testing.T) {
	t.Parallel()
	if _, err := Wildlife(30.27, -97.74, "12/07/2026"); !errors.Is(err, skua.ErrProvider) {
		t.Errorf("err = %v, want ErrProvider", err)
	}
}

// TestRemoveLegacyBirds checks old bird lists go and every other file stays.
func TestRemoveLegacyBirds(t *testing.T) {
	t.Parallel()
	dir := t.TempDir()
	files := []string{
		"birds_30.27_-97.74_2026-12-01.json", "wildlife_30.27_-97.74_2026-12-08.json", "birds_notes.txt",
	}
	for _, name := range files {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("{}"), 0o600); err != nil {
			t.Fatalf("write %s: %v", name, err)
		}
	}
	removeLegacyBirds(dir)
	removeLegacyBirds("")
	entries, err := os.ReadDir(dir)
	if err != nil {
		t.Fatalf("read dir: %v", err)
	}
	got := []string{}
	for _, e := range entries {
		got = append(got, e.Name())
	}
	want := []string{"birds_notes.txt", "wildlife_30.27_-97.74_2026-12-08.json"}
	if !slices.Equal(got, want) {
		t.Errorf("left = %v, want %v", got, want)
	}
}

// TestEventNotes checks the overlap decodes, an indoor event gets an empty
// list, and bad notes are refused.
func TestEventNotes(t *testing.T) {
	t.Parallel()
	notes := `[{"kind":"wings","title":"On the wing","text":"t","group":"butterflies",` +
		`"start":"2026-07-20T10:00:00Z","end":"2026-07-20T16:00:00Z"}]`
	start := time.Date(2026, 7, 20, 15, 0, 0, 0, time.UTC).Unix()
	tests := []struct {
		NotesJSON string
		Title     string
		HasCoords bool
		Lat       float64
		WantKinds []string
		Want      error
	}{{ // Test 0: An outdoor event overlapping the window.
		NotesJSON: notes, Title: "Picnic", WantKinds: []string{"wings"},
	}, { // Test 1: An indoor event.
		NotesJSON: notes, Title: "Dentist", WantKinds: []string{},
	}, { // Test 2: Coordinates far from the place.
		NotesJSON: notes, Title: "Picnic", HasCoords: true, Lat: 40, WantKinds: []string{},
	}, { // Test 3: Malformed notes are rejected.
		NotesJSON: "{nope", Title: "Picnic", Want: skua.ErrProvider,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			out, err := EventNotes(test.NotesJSON, test.Title, "", start, start+3600, test.HasCoords,
				test.Lat, -122.33, 47.61, -122.33)
			if !errors.Is(err, test.Want) {
				t.Fatalf("err = %v, want %v", err, test.Want)
			}
			if test.Want != nil {
				return
			}
			var got []skua.FieldNote
			if err := json.Unmarshal([]byte(out), &got); err != nil {
				t.Fatalf("decode %q: %v", out, err)
			}
			kinds := []string{}
			for _, n := range got {
				kinds = append(kinds, n.Kind)
			}
			if !slices.Equal(kinds, test.WantKinds) {
				t.Errorf("kinds = %v, want %v", kinds, test.WantKinds)
			}
		})
	}
}
