package skua

import (
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
	"github.com/google/go-cmp/cmp/cmpopts"
)

// timePtr returns a pointer to t, for the optional times of a call.
func timePtr(t time.Time) *time.Time { return &t }

// ptr returns a pointer to v, for the optional shares of a score.
func ptr(v float64) *float64 { return &v }

// testRainDay is a station's reports for a day with rain from 12:25 to 13:40.
func testRainDay() *RainStation {
	return &RainStation{ID: "KXYZ", Km: 8, Reports: []string{
		"METAR KXYZ 171553Z 18008KT 10SM BKN030 18/14 A2990 RMK AO2",
		"METAR KXYZ 171453Z 18008KT 10SM BKN030 18/14 A2990 RMK AO2",
		"METAR KXYZ 171353Z 18008KT 10SM BKN025 18/16 A2990 RMK AO2 RAE40 P0012",
		"METAR KXYZ 171253Z 18008KT 5SM -RA OVC015 18/16 A2990 RMK AO2 RAB25 P0002",
		"METAR KXYZ 171153Z 18008KT 10SM BKN030 20/14 A2990 RMK AO2",
		"METAR KXYZ 171053Z 18008KT 10SM BKN030 20/14 A2990 RMK AO2",
	}}
}

// TestScoreRain checks each kind of call against the rain the station reported.
func TestScoreRain(t *testing.T) {
	t.Parallel()
	station := testRainDay()
	calls := []RainCall{
		{At: utc(17, 10, 30), Outlook: "dry", Through: timePtr(utc(17, 11, 30)), Said: "Dry for the next hour"},
		{At: utc(17, 12, 0), Outlook: "starts", Start: timePtr(utc(17, 12, 20)), Said: "Rain in 20 min"},
		{At: utc(17, 12, 10), Outlook: "dry", Through: timePtr(utc(17, 13, 10)), Said: "Dry for the next hour"},
		{At: utc(17, 13, 0), Outlook: "unknown"},
		{At: utc(17, 14, 0), Outlook: "falling", Said: "Rain now"},
		{At: utc(17, 15, 30), Outlook: "dry", Through: timePtr(utc(17, 16, 30)), Said: "Dry for the next hour"},
		{At: utc(17, 16, 0), Outlook: "dry", Through: timePtr(utc(17, 17, 0)), Said: "Dry for the next hour", Station: station},
	}
	for i := range calls[:6] {
		calls[i].Station = &RainStation{ID: "KXYZ"}
	}
	tests := []struct {
		WantResult RainScore
		From, To   time.Time
	}{{ // Test 0: One of each outcome, an unknown, and two calls the reports do not cover yet.
		From: utc(17, 0, 0), To: utc(18, 0, 0),
		WantResult: RainScore{
			From: utc(17, 0, 0), To: utc(18, 0, 0),
			Calls: 7, Unknown: 1, Pending: 2, Hits: 1, FalseAlarms: 1, Misses: 1, CorrectDry: 1,
			Caught: ptr(0.5), Trusted: ptr(0.5),
			StartError: StartError{Count: 1, MedianMinutes: 5, MeanAbsMinutes: 5},
			Wrong: []WrongCall{
				{At: utc(17, 12, 10), Said: "Dry for the next hour", Kind: "miss", Station: "KXYZ"},
				{At: utc(17, 14, 0), Said: "Rain now", Kind: "falseAlarm", Station: "KXYZ"},
			},
		},
	}, { // Test 1: A period with only the dry morning call.
		From: utc(17, 10, 0), To: utc(17, 11, 0),
		WantResult: RainScore{
			From: utc(17, 10, 0), To: utc(17, 11, 0), Calls: 1, CorrectDry: 1,
		},
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			got := ScoreRain(calls, test.From, test.To)
			if diff := cmp.Diff(test.WantResult, got, cmpopts.EquateEmpty()); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestTruthOf checks the wet stretches built from remark times, report weather, and hourly
// amounts.
func TestTruthOf(t *testing.T) {
	t.Parallel()
	read := func(raw string, ref time.Time) metarReport {
		rep, err := parseMetar(raw, ref)
		if err != nil {
			t.Fatalf("parseMetar(%q): %v", raw, err)
		}
		return rep
	}
	tests := []struct {
		WantResult stationTruth
		Reports    []string
	}{{ // Test 0: Remark times bound the stretch exactly.
		Reports: []string{
			"METAR KXYZ 171253Z 18008KT 5SM -RA OVC015 RMK AO2 RAB25",
			"METAR KXYZ 171353Z 18008KT 10SM BKN025 RMK AO2 RAE40",
		},
		WantResult: stationTruth{
			Spans:  []wetSpan{{Start: utc(17, 12, 25), End: utc(17, 13, 40), Exact: true}},
			Latest: utc(17, 13, 53),
		},
	}, { // Test 1: Rain seen only in a report holds until a dry report.
		Reports: []string{
			"METAR KXYZ 171253Z 18008KT 5SM RA OVC015 RMK",
			"METAR KXYZ 171353Z 18008KT 10SM BKN025 RMK",
		},
		WantResult: stationTruth{
			Spans:  []wetSpan{{Start: utc(17, 12, 53), End: utc(17, 13, 53)}},
			Latest: utc(17, 13, 53),
		},
	}, { // Test 2: An hourly amount with no other sign marks its hour wet.
		Reports: []string{"METAR KXYZ 171353Z 18008KT 10SM BKN025 RMK AO1 P0005"},
		WantResult: stationTruth{
			Spans:  []wetSpan{{Start: utc(17, 12, 53), End: utc(17, 13, 53)}},
			Latest: utc(17, 13, 53),
		},
	}, { // Test 3: Rain still falling at the last report runs to it.
		Reports: []string{"METAR KXYZ 171353Z 18008KT 5SM -RA OVC015 RMK AO2 RAB30"},
		WantResult: stationTruth{
			Spans:  []wetSpan{{Start: utc(17, 13, 30), End: utc(17, 13, 53), Exact: true}},
			Latest: utc(17, 13, 53),
		},
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			var reps []metarReport
			for _, raw := range test.Reports {
				reps = append(reps, read(raw, utc(17, 14, 0)))
			}
			got := truthOf(reps)
			if diff := cmp.Diff(test.WantResult, got, cmpopts.EquateEmpty()); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestReadRainCalls checks the log reader on good lines, blank lines, and a broken line.
func TestReadRainCalls(t *testing.T) {
	t.Parallel()
	tests := []struct {
		In        string
		WantCount int
		WantErr   bool
	}{{ // Test 0: Two calls with a blank line between.
		In:        `{"at":"2026-12-17T12:00:00Z","outlook":"dry"}` + "\n\n" + `{"at":"2026-12-17T12:10:00Z","outlook":"starts"}` + "\n",
		WantCount: 2,
	}, { // Test 1: An empty log.
		In: "",
	}, { // Test 2: A broken line is an error.
		In:      `{"at":"2026-12-17T12:00:00Z","outlook":"dry"}` + "\n{not json\n",
		WantErr: true,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			got, err := ReadRainCalls(strings.NewReader(test.In))
			if (err != nil) != test.WantErr {
				t.Fatalf("ReadRainCalls error = %v, want error %v", err, test.WantErr)
			}
			if len(got) != test.WantCount {
				t.Errorf("ReadRainCalls returned %d calls, want %d", len(got), test.WantCount)
			}
		})
	}
}
