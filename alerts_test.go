package skua

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
)

// nwsAlertsBody is a canned NWS active-alerts response with two alerts listed
// least severe first, to exercise the sort.
const nwsAlertsBody = `{
  "features": [
    {
      "properties": {
        "event": "Heat Advisory",
        "headline": "Heat Advisory until 8 PM",
        "severity": "Moderate",
        "urgency": "Expected",
        "areaDesc": "Travis, TX",
        "onset": "2026-07-19T12:00:00-05:00",
        "ends": null,
        "expires": "2026-07-20T01:00:00-05:00",
        "description": "Hot.",
        "instruction": "Drink water."
      }
    },
    {
      "properties": {
        "event": "Flood Warning",
        "headline": "Flood Warning until 7:28 PM",
        "severity": "Severe",
        "urgency": "Immediate",
        "areaDesc": "Webb, TX",
        "onset": "2026-07-19T21:07:00-05:00",
        "ends": "2026-07-20T19:28:00-05:00",
        "expires": "2026-07-20T12:15:00-05:00",
        "description": "Flooding ongoing.",
        "instruction": "Turn around."
      }
    }
  ]
}`

// TestNWSAlerts verifies normalization, the ends fallback, and severity order.
func TestNWSAlerts(t *testing.T) {
	t.Parallel()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("User-Agent") == "" {
			t.Error("missing User-Agent header")
		}
		_, _ = w.Write([]byte(nwsAlertsBody))
	}))
	defer srv.Close()

	got, err := NewNWSAlerts(WithAlertsBaseURL(srv.URL)).Alerts(context.Background(), Location{Lat: 27.51, Lon: -99.51})
	if err != nil {
		t.Fatalf("Alerts: %v", err)
	}
	want := Alerts{Alerts: []Alert{
		{
			Event:       "Flood Warning",
			Headline:    "Flood Warning until 7:28 PM",
			Severity:    "Severe",
			Urgency:     "Immediate",
			Area:        "Webb, TX",
			Onset:       time.Date(2026, 7, 20, 2, 7, 0, 0, time.UTC),
			Ends:        time.Date(2026, 7, 21, 0, 28, 0, 0, time.UTC),
			Description: "Flooding ongoing.",
			Instruction: "Turn around.",
		},
		{
			Event:       "Heat Advisory",
			Headline:    "Heat Advisory until 8 PM",
			Severity:    "Moderate",
			Urgency:     "Expected",
			Area:        "Travis, TX",
			Onset:       time.Date(2026, 7, 19, 17, 0, 0, 0, time.UTC),
			Ends:        time.Date(2026, 7, 20, 6, 0, 0, 0, time.UTC),
			Description: "Hot.",
			Instruction: "Drink water.",
		},
	}}
	if diff := cmp.Diff(want, got); diff != "" {
		t.Errorf("alerts mismatch (-want +got):\n%s", diff)
	}
}

// TestNWSAlertsRecorded reads recorded answers into the shared golden files,
// which the watch's own decoder is held to as well.
func TestNWSAlertsRecorded(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Answer string
		Golden string
	}{{ // Test 0: Every severity, with null ends and instructions.
		Answer: "testdata/nws_alerts.json", Golden: "testdata/nws_alerts_core.json",
	}, { // Test 1: Notices that are over, taken back, or not real, among ones that stand.
		Answer: "testdata/nws_alerts_over.json", Golden: "testdata/nws_alerts_over_core.json",
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			body, err := os.ReadFile(test.Answer)
			if err != nil {
				t.Fatalf("read answer: %v", err)
			}
			golden, err := os.ReadFile(test.Golden)
			if err != nil {
				t.Fatalf("read golden: %v", err)
			}
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				_, _ = w.Write(body)
			}))
			defer srv.Close()
			got, err := NewNWSAlerts(WithAlertsBaseURL(srv.URL)).Alerts(context.Background(), Location{Lat: 40.8, Lon: -74.5})
			if err != nil {
				t.Fatalf("Alerts: %v", err)
			}
			out, err := json.MarshalIndent(got, "", "  ")
			if err != nil {
				t.Fatalf("marshal: %v", err)
			}
			if diff := cmp.Diff(string(golden), string(out)+"\n"); diff != "" {
				t.Errorf("golden mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestNotStanding covers each reason a notice is left out, and that a missing
// or unknown value never is one.
func TestNotStanding(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Urgency     string
		MessageType string
		Status      string
		WantResult  bool
	}{
		{Urgency: "Expected", MessageType: "Alert", Status: "Actual", WantResult: false}, // Test 0: An ordinary warning.
		{WantResult: false}, // Test 1: Nothing stated.
		{Urgency: "Soon", MessageType: "New", Status: "New", WantResult: false},     // Test 2: Unknown values.
		{Urgency: "Past", MessageType: "Alert", Status: "Actual", WantResult: true}, // Test 3: Over.
		{Urgency: "PAST", WantResult: true},                                         // Test 4: Any letter case.
		{MessageType: "cancel", WantResult: true},                                   // Test 5: Taken back.
		{Status: "Test", WantResult: true},                                          // Test 6: A test.
		{Status: "exercise", WantResult: true},                                      // Test 7: An exercise.
		{Status: "System", WantResult: true},                                        // Test 8: A system message.
		{Status: "Draft", WantResult: true},                                         // Test 9: A draft.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if got := notStanding(test.Urgency, test.MessageType, test.Status); got != test.WantResult {
				t.Errorf("notStanding = %v, want %v", got, test.WantResult)
			}
		})
	}
}

// TestNWSAlertsUncovered treats the 400 for out-of-coverage points as empty.
func TestNWSAlertsUncovered(t *testing.T) {
	t.Parallel()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusBadRequest)
	}))
	defer srv.Close()
	got, err := NewNWSAlerts(WithAlertsBaseURL(srv.URL)).Alerts(context.Background(), Location{Lat: 64.15, Lon: -21.94})
	if err != nil {
		t.Fatalf("Alerts: %v", err)
	}
	if len(got.Alerts) != 0 {
		t.Errorf("alerts = %+v, want empty", got.Alerts)
	}
}

// TestNWSAlertsErrors covers a server error and an invalid location.
func TestNWSAlertsErrors(t *testing.T) {
	t.Parallel()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusInternalServerError)
	}))
	defer srv.Close()
	p := NewNWSAlerts(WithAlertsBaseURL(srv.URL))
	if _, err := p.Alerts(context.Background(), Location{Lat: 1, Lon: 1}); !errors.Is(err, ErrProvider) {
		t.Errorf("non-200: want ErrProvider, got %v", err)
	}
	if _, err := p.Alerts(context.Background(), Location{Lat: 200, Lon: 1}); !errors.Is(err, ErrLocation) {
		t.Errorf("bad location: want ErrLocation, got %v", err)
	}
}

// TestNWSAlertsNoList checks an answer without a list of warnings is a failed
// check, and one with an empty list is an all clear.
func TestNWSAlertsNoList(t *testing.T) {
	t.Parallel()
	tests := []struct {
		In   string
		Want error
	}{{ // Test 0: An answer that says nothing.
		In: `{}`, Want: ErrProvider,
	}, { // Test 1: A null list.
		In: `{"features":null}`, Want: ErrProvider,
	}, { // Test 2: No warnings.
		In: `{"features":[]}`, Want: nil,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
				_, _ = w.Write([]byte(test.In))
			}))
			defer srv.Close()
			_, err := NewNWSAlerts(WithAlertsBaseURL(srv.URL)).Alerts(context.Background(), Location{Lat: 1, Lon: 1})
			if !errors.Is(err, test.Want) {
				t.Errorf("want %v, got %v", test.Want, err)
			}
		})
	}
}

// TestSeverityRank checks the severity ordering.
func TestSeverityRank(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Severity string
		WantRank int
	}{
		{Severity: "Extreme", WantRank: 0},  // Test 0: Extreme first.
		{Severity: "Severe", WantRank: 1},   // Test 1: Severe.
		{Severity: "Moderate", WantRank: 2}, // Test 2: Moderate.
		{Severity: "Minor", WantRank: 3},    // Test 3: Minor.
		{Severity: "Unknown", WantRank: 4},  // Test 4: Unknown last.
		{Severity: "", WantRank: 4},         // Test 5: Empty treated as unknown.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if got := severityRank(test.Severity); got != test.WantRank {
				t.Errorf("severityRank(%q) = %d, want %d", test.Severity, got, test.WantRank)
			}
		})
	}
}
