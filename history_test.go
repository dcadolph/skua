package skua

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
	"github.com/google/go-cmp/cmp/cmpopts"
)

// historyBody is a canned Open-Meteo past-days response in Central Standard
// Time, with one day and one hour missing values.
const historyBody = `{
  "utc_offset_seconds": -21600,
  "hourly": {"time": [1764828000, 1764831600, 1764835200], "pressure_msl": [1015.2, null, 1009.8]},
  "daily": {
    "time": [1764741600, 1764828000, 1764914400],
    "temperature_2m_max": [24.1, null, 19.5],
    "temperature_2m_min": [12.3, 11.0, 6.2],
    "precipitation_sum": [0, 0.4, 3.1],
    "daylight_duration": [36000, 35990, null]
  }
}`

// TestOpenMeteoHistory decodes a canned response, skips missing values, dates
// each day in the place's zone, and asks for the right series.
func TestOpenMeteoHistory(t *testing.T) {
	t.Parallel()
	var query string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		query = r.URL.RawQuery
		_, _ = w.Write([]byte(historyBody))
	}))
	defer srv.Close()

	got, err := NewOpenMeteoHistory(WithHistoryBaseURL(srv.URL)).History(context.Background(),
		Location{Lat: 30.27, Lon: -97.74})
	if err != nil {
		t.Fatalf("History: %v", err)
	}
	zone := time.FixedZone("local", -21600)
	want := History{
		Days: []HistoryDay{
			{Date: time.Unix(1764741600, 0).In(zone), HighC: 24.1, LowC: 12.3, DaylightSec: 36000},
			{Date: time.Unix(1764914400, 0).In(zone), HighC: 19.5, LowC: 6.2, PrecipSumMM: 3.1},
		},
		Hours: []HistoryHour{
			{Time: time.Unix(1764828000, 0).In(zone), PressureHPa: 1015.2},
			{Time: time.Unix(1764835200, 0).In(zone), PressureHPa: 1009.8},
		},
	}
	if diff := cmp.Diff(want, got, cmpopts.EquateEmpty()); diff != "" {
		t.Errorf("mismatch (-want +got):\n%s", diff)
	}
	if got.Days[1].Date.Hour() != 0 {
		t.Errorf("day starts at hour %d in the place's zone, want 0", got.Days[1].Date.Hour())
	}
	for _, part := range []string{"past_days=92", "forecast_days=1", "hourly=pressure_msl", "timezone=auto"} {
		if !slices.Contains(strings.Split(query, "&"), part) {
			t.Errorf("query %q missing %q", query, part)
		}
	}
}

// TestOpenMeteoHistoryErrors covers a bad location, a bad status, and bad JSON.
func TestOpenMeteoHistoryErrors(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Want   error
		Status int
		Body   string
		Loc    Location
	}{{ // Test 0: Invalid location.
		Want: ErrLocation, Status: http.StatusOK, Body: historyBody, Loc: Location{Lat: 91},
	}, { // Test 1: Upstream error status.
		Want: ErrProvider, Status: http.StatusBadGateway, Body: "", Loc: Location{Lat: 1, Lon: 1},
	}, { // Test 2: Malformed JSON.
		Want: ErrProvider, Status: http.StatusOK, Body: "{", Loc: Location{Lat: 1, Lon: 1},
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				w.WriteHeader(test.Status)
				_, _ = w.Write([]byte(test.Body))
			}))
			defer srv.Close()
			_, err := NewOpenMeteoHistory(WithHistoryBaseURL(srv.URL)).History(context.Background(), test.Loc)
			if !errors.Is(err, test.Want) {
				t.Errorf("err = %v, want %v", err, test.Want)
			}
		})
	}
}
