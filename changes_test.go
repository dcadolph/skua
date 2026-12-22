package skua

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
	"github.com/google/go-cmp/cmp/cmpopts"
)

// changeDay is the day the change tests compare.
var changeDay = time.Date(2026, 12, 4, 6, 0, 0, 0, time.UTC) //nolint:gochecknoglobals // Not modified, simplifies testing.

// changeForecast builds a one-day forecast with a high, a rain chance, and, when
// wetHour is not negative, rain due at that many hours into the day.
func changeForecast(highC float64, rainProb, wetHour int) Forecast {
	f := Forecast{Daily: []DailyPoint{{Date: changeDay, HighC: highC, PrecipProb: rainProb}}}
	for i := 0; i < 24; i++ {
		h := HourlyPoint{Time: changeDay.Add(time.Duration(i) * time.Hour)}
		if wetHour >= 0 && i >= wetHour {
			h.PrecipProb = 70
		}
		f.Hourly = append(f.Hourly, h)
	}
	return f
}

// TestForecastChanges checks each change at and below its threshold and the
// order the voice reads them in.
func TestForecastChanges(t *testing.T) {
	t.Parallel()
	tests := []struct {
		WantResult []ForecastChange
		Prev       Forecast
		Cur        Forecast
	}{{ // Test 0: Nothing moved.
		WantResult: nil, Prev: changeForecast(30, 20, -1), Cur: changeForecast(30, 20, -1),
	}, { // Test 1: High up four degrees.
		WantResult: []ForecastChange{{Kind: ChangeHigh, Was: 30, Now: 34}},
		Prev:       changeForecast(30, 20, -1), Cur: changeForecast(34, 20, -1),
	}, { // Test 2: High up two degrees is noise.
		WantResult: nil, Prev: changeForecast(30, 20, -1), Cur: changeForecast(32, 20, -1),
	}, { // Test 3: Rain chance up 45 points.
		WantResult: []ForecastChange{{Kind: ChangeRainChance, Was: 20, Now: 65}},
		Prev:       changeForecast(30, 20, -1), Cur: changeForecast(30, 65, -1),
	}, { // Test 4: Rain three hours earlier comes first, then the chance and high.
		WantResult: []ForecastChange{
			{
				Kind: ChangeRainArrival,
				Was:  float64(changeDay.Add(19 * time.Hour).Unix()),
				Now:  float64(changeDay.Add(16 * time.Hour).Unix()),
			},
			{Kind: ChangeRainChance, Was: 30, Now: 70},
			{Kind: ChangeHigh, Was: 30, Now: 26},
		},
		Prev: changeForecast(30, 30, 19), Cur: changeForecast(26, 70, 16),
	}, { // Test 5: Rain one hour later is noise.
		WantResult: nil, Prev: changeForecast(30, 60, 15), Cur: changeForecast(30, 60, 16),
	}, { // Test 6: A previous forecast that misses today compares nothing.
		WantResult: nil,
		Prev:       Forecast{Daily: []DailyPoint{{Date: changeDay.AddDate(0, 0, -1), HighC: 10}}},
		Cur:        changeForecast(30, 20, -1),
	}, { // Test 7: An empty current forecast compares nothing.
		WantResult: nil, Prev: changeForecast(30, 20, -1), Cur: Forecast{},
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			got := ForecastChanges(test.Prev, test.Cur)
			if diff := cmp.Diff(test.WantResult, got, cmpopts.EquateEmpty()); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestChangeLine phrases the first change in the listener's units against the
// named earlier forecast.
func TestChangeLine(t *testing.T) {
	t.Parallel()
	arrival := ForecastChange{Kind: ChangeRainArrival, Was: 19 * 3600, Now: 16 * 3600}
	tests := []struct {
		WantResult string
		Since      string
		In         []ForecastChange
		Imperial   bool
	}{{ // Test 0: Nothing to say.
		WantResult: "", Since: sinceYesterday, In: nil,
	}, { // Test 1: Rain earlier.
		WantResult: "Rain now due about 3 hours earlier than yesterday's forecast.", Since: sinceYesterday,
		In: []ForecastChange{arrival},
	}, { // Test 2: Rain later.
		WantResult: "Rain now due about 3 hours later than yesterday's forecast.", Since: sinceYesterday,
		In: []ForecastChange{{Kind: ChangeRainArrival, Was: 16 * 3600, Now: 19 * 3600}},
	}, { // Test 3: Rain chance down.
		WantResult: "Today's rain chance down from 70% to 30% since yesterday's forecast.", Since: sinceYesterday,
		In: []ForecastChange{{Kind: ChangeRainChance, Was: 70, Now: 30}},
	}, { // Test 4: High up in Fahrenheit.
		WantResult: "The high came up 6° since yesterday's forecast, to 92°.", Since: sinceYesterday, Imperial: true,
		In: []ForecastChange{{Kind: ChangeHigh, Was: 30, Now: 33.3}},
	}, { // Test 5: High down in Celsius.
		WantResult: "The high came down 4° since yesterday's forecast, to 26°.", Since: sinceYesterday,
		In: []ForecastChange{{Kind: ChangeHigh, Was: 30, Now: 26}},
	}, { // Test 6: Only the first change is spoken.
		WantResult: "Rain now due about 3 hours earlier than yesterday's forecast.", Since: sinceYesterday,
		In: []ForecastChange{arrival, {Kind: ChangeHigh, Was: 30, Now: 26}},
	}, { // Test 7: A same-day correction names the earlier forecast's time.
		WantResult: "Rain now due about 3 hours earlier than the 7:10 AM forecast.",
		Since:      "the 7:10 AM forecast", In: []ForecastChange{arrival},
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantResult, ChangeLine(test.In, test.Imperial, test.Since)); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestSpeakChangeFirst puts a change since yesterday ahead of a notebook fact.
func TestSpeakChangeFirst(t *testing.T) {
	t.Parallel()
	prev := changeForecast(30, 20, -1)
	cur := changeForecast(30, 65, -1)
	cur.Current = Current{Condition: "Overcast", TempC: 20, IsDay: true}
	cur.Daily[0].PrecipSumMM = 8
	hist := History{Days: bookDays(12, notebookNow, nil)}
	got, err := NewTemplateVoicer().Speak(context.Background(), cur,
		VoiceOpts{Level: LevelBonxie, Previous: &prev, History: hist})
	if err != nil {
		t.Fatalf("Speak: %v", err)
	}
	if !strings.Contains(got.Briefing, "Today's rain chance up from 20% to 65% since yesterday's forecast.") {
		t.Errorf("briefing missing the change: %q", got.Briefing)
	}
	if strings.Contains(got.Briefing, "First real rain") {
		t.Errorf("briefing has two insights: %q", got.Briefing)
	}
}
