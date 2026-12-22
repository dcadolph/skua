package skua

import (
	"fmt"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
)

// TestWarningVoice builds the flat warning line and skips watches and advisories.
func TestWarningVoice(t *testing.T) {
	t.Parallel()
	central := time.FixedZone("CST", -6*3600)
	ends := time.Date(2026, 12, 4, 0, 15, 0, 0, time.UTC)
	tests := []struct {
		Alerts     []Alert
		WantVoice  Voice
		WantActive bool
	}{{ // Test 0: No alerts.
		WantActive: false,
	}, { // Test 1: A watch and an advisory are not warnings.
		Alerts:     []Alert{{Event: "Tornado Watch"}, {Event: "Wind Advisory"}},
		WantActive: false,
	}, { // Test 2: The first warning wins, timed in the zone, with the rest as the briefing.
		Alerts: []Alert{
			{Event: "Wind Advisory"},
			{Event: "Severe Thunderstorm Warning", Ends: ends,
				Instruction: "For your protection move to an interior room.\n  Stay away from windows."},
			{Event: "Flood Warning"},
		},
		WantVoice: Voice{
			Line:     "Severe thunderstorm warning until 6:15 PM. For your protection move to an interior room.",
			Briefing: "Stay away from windows.",
		},
		WantActive: true,
	}, { // Test 3: No end and no instruction.
		Alerts: []Alert{{Event: "Flood Warning"}},
		WantVoice: Voice{
			Line: "Flood warning in effect. Check the alert for what to do.",
		},
		WantActive: true,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			got, active := WarningVoice(Alerts{Alerts: test.Alerts}, central)
			if active != test.WantActive {
				t.Errorf("active = %v, want %v", active, test.WantActive)
			}
			if diff := cmp.Diff(test.WantVoice, got); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}
