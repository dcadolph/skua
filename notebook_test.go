package skua

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
)

// notebookNow is the reference moment for notebook tests, a Friday.
var notebookNow = time.Date(2026, 12, 4, 9, 0, 0, 0, time.UTC) //nolint:gochecknoglobals // Not modified, simplifies testing.

// bookDays builds past days ending yesterday plus today, oldest first, with mild
// steady weather that trips no rule, then lets edit change any day by its index.
func bookDays(past int, today time.Time, edit func(i int, d *HistoryDay)) []HistoryDay {
	days := make([]HistoryDay, past+1)
	for i := range days {
		days[i] = HistoryDay{Date: today.AddDate(0, 0, i-past), HighC: 25, LowC: 15}
		if edit != nil {
			edit(i, &days[i])
		}
	}
	return days
}

// TestNotebookFact checks each rule fires at its threshold, stays quiet below
// it, and yields to higher priority rules.
func TestNotebookFact(t *testing.T) {
	t.Parallel()
	mild := DailyPoint{HighC: 25, LowC: 15}
	sunday := time.Date(2026, 12, 6, 0, 0, 0, 0, time.UTC)
	tests := []struct {
		WantResult string
		Days       []HistoryDay
		Hours      []HistoryHour
		Today      DailyPoint
		Current    Current
		Imperial   bool
	}{{ // Test 0: No history says nothing.
		WantResult: "", Today: mild,
	}, { // Test 1: Rain after ten dry days.
		WantResult: "First real rain in 10 days.",
		Days:       bookDays(10, notebookNow, nil), Today: DailyPoint{HighC: 25, LowC: 15, PrecipSumMM: 6},
	}, { // Test 2: Rain after three dry days is not notable.
		WantResult: "",
		Days: bookDays(10, notebookNow, func(i int, d *HistoryDay) {
			if i == 6 {
				d.PrecipSumMM = 4
			}
		}),
		Today: DailyPoint{HighC: 25, LowC: 15, PrecipSumMM: 6},
	}, { // Test 3: Raining right now counts even when the daily total lags.
		WantResult: "First real rain in 8 days.",
		Days:       bookDays(8, notebookNow, nil), Today: mild, Current: Current{PrecipMM: 2},
	}, { // Test 4: First day under 90 after six hot days, in Fahrenheit.
		WantResult: "First day under 90° in 6 days.", Imperial: true,
		Days:  bookDays(6, notebookNow, func(i int, d *HistoryDay) { d.HighC = 34 }),
		Today: DailyPoint{HighC: 30, LowC: 15},
	}, { // Test 5: The same break in Celsius.
		WantResult: "First day under 32° in 6 days.",
		Days:       bookDays(6, notebookNow, func(i int, d *HistoryDay) { d.HighC = 34 }),
		Today:      DailyPoint{HighC: 30, LowC: 15},
	}, { // Test 6: Pressure down nine millibars in a day.
		WantResult: "Pressure down 9 millibars since this time yesterday.",
		Days:       bookDays(3, notebookNow, nil), Today: mild, Current: Current{Time: notebookNow},
		Hours: []HistoryHour{
			{Time: notebookNow.Add(-24 * time.Hour), PressureHPa: 1015.4},
			{Time: notebookNow.Add(30 * time.Minute), PressureHPa: 1006.2},
		},
	}, { // Test 7: A small pressure change is not notable.
		WantResult: "",
		Days:       bookDays(3, notebookNow, nil), Today: mild, Current: Current{Time: notebookNow},
		Hours: []HistoryHour{
			{Time: notebookNow.Add(-24 * time.Hour), PressureHPa: 1015},
			{Time: notebookNow, PressureHPa: 1011},
		},
	}, { // Test 8: No hour near yesterday means no pressure fact.
		WantResult: "",
		Days:       bookDays(3, notebookNow, nil), Today: mild, Current: Current{Time: notebookNow},
		Hours: []HistoryHour{
			{Time: notebookNow.Add(-30 * time.Hour), PressureHPa: 1030},
			{Time: notebookNow, PressureHPa: 1006},
		},
	}, { // Test 9: Coolest morning across the whole month.
		WantResult: "Coolest morning in at least a month.",
		Days:       bookDays(30, notebookNow, nil), Today: DailyPoint{HighC: 25, LowC: 10},
	}, { // Test 10: Warmest day in twelve days.
		WantResult: "Warmest day in 12 days.",
		Days: bookDays(20, notebookNow, func(i int, d *HistoryDay) {
			if i < 8 {
				d.HighC = 30
			}
		}),
		Today: DailyPoint{HighC: 27, LowC: 15},
	}, { // Test 11: Nine cooler days is short of a record.
		WantResult: "",
		Days:       bookDays(9, notebookNow, nil), Today: DailyPoint{HighC: 25, LowC: 10},
	}, { // Test 12: Fourteen dry days is counted aloud.
		WantResult: "14 days now without real rain.",
		Days:       bookDays(13, notebookNow, nil), Today: mild,
	}, { // Test 13: Fifteen dry days waits for the next week mark.
		WantResult: "",
		Days:       bookDays(14, notebookNow, nil), Today: mild,
	}, { // Test 14: Sunday daylight check.
		WantResult: "12 more minutes of daylight than a week ago.",
		Days: bookDays(8, sunday, func(i int, d *HistoryDay) {
			d.DaylightSec = 36000
			if i == 8 {
				d.DaylightSec = 36720
			}
			if i == 7 {
				d.PrecipSumMM = 3
			}
		}),
		Today: mild,
	}, { // Test 15: The same change on a weekday stays quiet.
		WantResult: "",
		Days: bookDays(8, notebookNow, func(i int, d *HistoryDay) {
			d.DaylightSec = 36000
			if i == 8 {
				d.DaylightSec = 36720
			}
			if i == 7 {
				d.PrecipSumMM = 3
			}
		}),
		Today: mild,
	}, { // Test 16: First freeze across forty days names the month the record starts.
		WantResult: "First freeze since at least October.",
		Days:       bookDays(40, notebookNow, nil), Today: DailyPoint{HighC: 8, LowC: -1},
	}, { // Test 17: A freeze yesterday makes today's freeze ordinary.
		WantResult: "",
		Days: bookDays(40, notebookNow, func(i int, d *HistoryDay) {
			if i == 39 {
				d.LowC = -2
			}
		}),
		Today: DailyPoint{HighC: 8, LowC: -1},
	}, { // Test 18: A freeze in a short record is not called a first.
		WantResult: "",
		Days:       bookDays(9, notebookNow, nil), Today: DailyPoint{HighC: 8, LowC: -1},
	}, { // Test 19: A two-month record says two months.
		WantResult: "Coolest morning in at least two months.",
		Days:       bookDays(60, notebookNow, nil), Today: DailyPoint{HighC: 25, LowC: 10},
	}, { // Test 20: A full record says three months.
		WantResult: "Warmest day in at least three months.",
		Days:       bookDays(92, notebookNow, nil), Today: DailyPoint{HighC: 31, LowC: 15},
	}, { // Test 21: First rain outranks a coolest morning.
		WantResult: "First real rain in at least a month.",
		Days:       bookDays(30, notebookNow, nil), Today: DailyPoint{HighC: 25, LowC: 10, PrecipSumMM: 5},
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			f := Forecast{Current: test.Current, Daily: []DailyPoint{test.Today}}
			got := notebookFact(f, History{Days: test.Days, Hours: test.Hours}, test.Imperial)
			if diff := cmp.Diff(test.WantResult, got); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestSpeakNotebookFact puts the notebook fact into the briefing in place of
// the week-shape clause.
func TestSpeakNotebookFact(t *testing.T) {
	t.Parallel()
	f := bankForecast("Rain", 20, true)
	f.Daily[0].PrecipSumMM = 8
	hist := History{Days: bookDays(12, notebookNow, nil)}
	got, err := NewTemplateVoicer().Speak(context.Background(), f, VoiceOpts{Level: LevelBonxie, History: hist})
	if err != nil {
		t.Fatalf("Speak: %v", err)
	}
	if !strings.Contains(got.Briefing, "First real rain in 12 days.") {
		t.Errorf("briefing missing the notebook fact: %q", got.Briefing)
	}
}
