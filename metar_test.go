package skua

import (
	"fmt"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
	"github.com/google/go-cmp/cmp/cmpopts"
)

// utc builds a UTC time in December 2026 for the tests.
func utc(day, hour, minute int) time.Time {
	return time.Date(2026, 12, day, hour, minute, 0, 0, time.UTC)
}

// TestParseMetar checks the observation time, present weather, remark times, and hourly
// amount read from raw reports.
func TestParseMetar(t *testing.T) {
	t.Parallel()
	tests := []struct {
		WantResult metarReport
		Raw        string
		Ref        time.Time
		WantErr    bool
	}{{ // Test 0: Light rain with its begin time and an hourly amount.
		Raw: "METAR KXYZ 171253Z 18008KT 10SM -RA BKN020 18/16 A2990 RMK AO2 RAB15 SLP120 P0003",
		Ref: utc(17, 13, 0),
		WantResult: metarReport{
			At: utc(17, 12, 53), Wet: true, HourlyHundredths: 3,
			Events: []rainEvent{{At: utc(17, 12, 15), Wet: true, Exact: true}},
		},
	}, { // Test 1: Rain that began in the last hour and ended before the report.
		Raw: "METAR KXYZ 171353Z 18008KT 10SM BKN020 18/16 A2990 RMK AO2 RAB1255E40 P0010",
		Ref: utc(17, 14, 0),
		WantResult: metarReport{
			At: utc(17, 13, 53), HourlyHundredths: 10,
			Events: []rainEvent{
				{At: utc(17, 12, 55), Wet: true, Exact: true},
				{At: utc(17, 13, 40), Exact: true},
			},
		},
	}, { // Test 2: Showers nearby, thunder alone, and blowing snow are not precipitation here.
		Raw:        "SPECI KXYZ 171410Z 18008KT 10SM VCSH TS BLSN BKN020 18/16 A2990 RMK AO2 TSB05",
		Ref:        utc(17, 14, 20),
		WantResult: metarReport{At: utc(17, 14, 10), HourlyHundredths: -1},
	}, { // Test 3: A report from the last day of the month read early in the next.
		Raw:        "METAR KXYZ 302353Z 00000KT 10SM CLR 01/M05 A3020",
		Ref:        time.Date(2027, 1, 1, 0, 10, 0, 0, time.UTC),
		WantResult: metarReport{At: time.Date(2026, 12, 30, 23, 53, 0, 0, time.UTC), HourlyHundredths: -1},
	}, { // Test 4: A begin minute past the report's minute belongs to the hour before.
		Raw: "SPECI KXYZ 171210Z 18008KT 3SM +TSRA OVC010 18/16 A2990 RMK AO2 RAB58",
		Ref: utc(17, 12, 30),
		WantResult: metarReport{
			At: utc(17, 12, 10), Wet: true, HourlyHundredths: -1,
			Events: []rainEvent{{At: utc(17, 11, 58), Wet: true, Exact: true}},
		},
	}, { // Test 5: Freezing rain and snow showers count, and a trace is zero.
		Raw:        "METAR KXYZ 171153Z 36010KT 2SM -FZRA SHSN OVC008 M01/M02 A2990 RMK AO2 P0000",
		Ref:        utc(17, 12, 0),
		WantResult: metarReport{At: utc(17, 11, 53), Wet: true},
	}, { // Test 6: A report with no time is an error.
		Raw:     "METAR KXYZ AUTO 18008KT 10SM CLR",
		Ref:     utc(17, 12, 0),
		WantErr: true,
	}, { // Test 7: An impossible time is an error.
		Raw:     "METAR KXYZ 172560Z 18008KT 10SM CLR",
		Ref:     utc(17, 12, 0),
		WantErr: true,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			got, err := parseMetar(test.Raw, test.Ref)
			if (err != nil) != test.WantErr {
				t.Fatalf("parseMetar error = %v, want error %v", err, test.WantErr)
			}
			if diff := cmp.Diff(test.WantResult, got, cmpopts.EquateEmpty()); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}
