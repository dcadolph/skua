package skua

import (
	"fmt"
	"testing"
)

// sampleForecast is a small forecast fixture for voice tests.
func sampleForecast() Forecast {
	return Forecast{
		Source:   "test",
		Location: Location{Lat: 30.27, Lon: -97.74},
		Current:  Current{TempC: 26, ApparentTempC: 28, Condition: "Overcast", WindKph: 12, Humidity: 70, IsDay: true},
		Daily:    []DailyPoint{{HighC: 31, LowC: 23, Condition: "Rain", PrecipProb: 60}},
	}
}

// TestParseVoiceLevel covers each level plus casing, trimming, and fallback.
func TestParseVoiceLevel(t *testing.T) {
	t.Parallel()
	tests := []struct {
		In   string
		Want VoiceLevel
	}{
		{In: "bonxie", Want: LevelBonxie},      // Test 0: Exact.
		{In: "plain", Want: LevelPlain},        // Test 1: Exact.
		{In: "PLAIN", Want: LevelPlain},        // Test 2: Uppercase.
		{In: "  bonxie ", Want: LevelBonxie},   // Test 3: Trimmed.
		{In: "", Want: DefaultVoiceLevel},      // Test 4: Empty falls back.
		{In: "sassy", Want: DefaultVoiceLevel}, // Test 5: Retired level falls back.
		{In: "dry", Want: DefaultVoiceLevel},   // Test 6: Retired level falls back.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if got := ParseVoiceLevel(test.In); got != test.Want {
				t.Errorf("ParseVoiceLevel(%q) = %q, want %q", test.In, got, test.Want)
			}
		})
	}
}
