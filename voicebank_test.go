package skua

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
)

// bankForecast builds a forecast fixture steered into a bucket.
func bankForecast(condition string, feels float64, isDay bool) Forecast {
	return Forecast{
		Source:   "test",
		Location: Location{Lat: 30.27, Lon: -97.74},
		Current: Current{
			Time:          time.Date(2026, 7, 19, 21, 0, 0, 0, time.UTC),
			Condition:     condition,
			TempC:         30,
			ApparentTempC: feels,
			WindKph:       10,
			WindGustKph:   18,
			IsDay:         isDay,
		},
		Daily: []DailyPoint{{HighC: 36, LowC: 24, Condition: condition, PrecipProb: 40}},
	}
}

// TestBucketFor classifies conditions into line bank buckets.
func TestBucketFor(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Condition string
		Feels     float64
		IsDay     bool
		Wind      float64
		Want      voiceBucket
	}{
		{Condition: "Thunderstorm", Feels: 25, IsDay: true, Want: bucketStorm},     // Test 0: Storm.
		{Condition: "Light snow", Feels: -2, IsDay: true, Want: bucketSnow},        // Test 1: Snow.
		{Condition: "Light rain", Feels: 20, IsDay: true, Want: bucketRain},        // Test 2: Rain.
		{Condition: "Drizzle", Feels: 18, IsDay: true, Want: bucketDrizzle},        // Test 3: Drizzle.
		{Condition: "Fog", Feels: 12, IsDay: true, Want: bucketFog},                // Test 4: Fog.
		{Condition: "Clear", Feels: 40, IsDay: true, Want: bucketHot},              // Test 5: Heat beats clear.
		{Condition: "Clear", Feels: -5, IsDay: true, Want: bucketCold},             // Test 6: Cold beats clear.
		{Condition: "Overcast", Feels: 20, IsDay: true, Want: bucketOvercast},      // Test 7: Overcast.
		{Condition: "Partly cloudy", Feels: 22, IsDay: true, Want: bucketPartly},   // Test 8: Partly.
		{Condition: "Clear", Feels: 22, IsDay: true, Want: bucketClearDay},         // Test 9: Clear day.
		{Condition: "Clear", Feels: 22, IsDay: false, Want: bucketClearNight},      // Test 10: Clear night.
		{Condition: "Cloudy", Feels: 20, IsDay: true, Want: bucketOvercast},        // Test 11: Cloudy is overcast.
		{Condition: "Mostly Cloudy", Feels: 20, IsDay: true, Want: bucketOvercast}, // Test 12: Mostly cloudy.
		{Condition: "Mostly Clear", Feels: 22, IsDay: true, Want: bucketClearDay},  // Test 13: Mostly clear.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			f := bankForecast(test.Condition, test.Feels, test.IsDay)
			if got := bucketFor(f); got != test.Want {
				t.Errorf("bucketFor(%q, feels %.0f) = %q, want %q", test.Condition, test.Feels, got, test.Want)
			}
		})
	}
}

// TestArtFor names the Bonxie picture for each bucket.
func TestArtFor(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Bucket  voiceBucket
		IsDay   bool
		WantArt string
	}{
		{Bucket: bucketStorm, IsDay: true, WantArt: ""},            // Test 0: Storms show no art.
		{Bucket: bucketRain, IsDay: true, WantArt: "rain"},         // Test 1: Rain.
		{Bucket: bucketDrizzle, IsDay: false, WantArt: "rain"},     // Test 2: Drizzle wears the rain coat.
		{Bucket: bucketSnow, IsDay: true, WantArt: "cold"},         // Test 3: Snow wears the cold cap.
		{Bucket: bucketCold, IsDay: false, WantArt: "cold"},        // Test 4: Cold.
		{Bucket: bucketFog, IsDay: true, WantArt: "fog"},           // Test 5: Fog.
		{Bucket: bucketHot, IsDay: true, WantArt: "hot"},           // Test 6: Hot.
		{Bucket: bucketClearDay, IsDay: true, WantArt: "clear"},    // Test 7: Clear day.
		{Bucket: bucketClearNight, IsDay: false, WantArt: "night"}, // Test 8: Clear night.
		{Bucket: bucketPartly, IsDay: true, WantArt: "clear"},      // Test 9: Partly by day.
		{Bucket: bucketOvercast, IsDay: false, WantArt: "night"},   // Test 10: Overcast at night.
		{Bucket: bucketWind, IsDay: true, WantArt: "clear"},        // Test 11: Wind by day.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantArt, artFor(test.Bucket, test.IsDay)); diff != "" {
				t.Errorf("artFor(%q, %v) mismatch (-want +got):\n%s", test.Bucket, test.IsDay, diff)
			}
		})
	}
}

// TestHourArt names Bonxie's picture for a forecast hour.
func TestHourArt(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Hour    HourlyPoint
		IsDay   bool
		WantArt string
	}{
		{Hour: HourlyPoint{Condition: "Partly Cloudy", ApparentTempC: 15}, IsDay: true, WantArt: "clear"},          // Test 0: Sun behind cloud by day.
		{Hour: HourlyPoint{Condition: "Clear", ApparentTempC: 8}, IsDay: false, WantArt: "night"},                  // Test 1: Clear night.
		{Hour: HourlyPoint{Condition: "Rain", ApparentTempC: 12}, IsDay: true, WantArt: "rain"},                    // Test 2: Rain.
		{Hour: HourlyPoint{Condition: "Cloudy", ApparentTempC: 12, PrecipMM: 1.2}, IsDay: true, WantArt: "rain"},   // Test 3: Rain amount under a cloudy label.
		{Hour: HourlyPoint{Condition: "Thunderstorms", ApparentTempC: 25}, IsDay: true, WantArt: ""},               // Test 4: Storms show no art.
		{Hour: HourlyPoint{Condition: "Clear", ApparentTempC: 36}, IsDay: true, WantArt: "hot"},                    // Test 5: Hot afternoon.
		{Hour: HourlyPoint{Condition: "Clear", ApparentTempC: -3}, IsDay: false, WantArt: "cold"},                  // Test 6: Freezing night.
		{Hour: HourlyPoint{Condition: "Foggy", ApparentTempC: 9}, IsDay: false, WantArt: "fog"},                    // Test 7: Fog.
		{Hour: HourlyPoint{Condition: "Cloudy", ApparentTempC: 12, PrecipMM: 0.2}, IsDay: false, WantArt: "night"}, // Test 8: A trace stays dry.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantArt, HourArt(test.Hour, test.IsDay)); diff != "" {
				t.Errorf("HourArt(%+v, %v) mismatch (-want +got):\n%s", test.Hour, test.IsDay, diff)
			}
		})
	}
}

// TestBucketForPrecipRate confirms a measurable precipitation rate overrides a
// stale condition string, while snow and storms keep their own buckets.
func TestBucketForPrecipRate(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Condition string
		PrecipMM  float64
		Want      voiceBucket
	}{
		{Condition: "Clear", PrecipMM: 2, Want: bucketRain},         // Test 0: Clear but raining.
		{Condition: "Overcast", PrecipMM: 0.5, Want: bucketRain},    // Test 1: Threshold rate.
		{Condition: "Clear", PrecipMM: 0.3, Want: bucketClearDay},   // Test 2: A trace is not rain.
		{Condition: "Snow", PrecipMM: 2, Want: bucketSnow},          // Test 3: Snow stays snow.
		{Condition: "Thunderstorm", PrecipMM: 2, Want: bucketStorm}, // Test 4: Storm stays storm.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			f := bankForecast(test.Condition, 20, true)
			f.Current.PrecipMM = test.PrecipMM
			if got := bucketFor(f); got != test.Want {
				t.Errorf("bucketFor(%q, %.2f mm) = %q, want %q", test.Condition, test.PrecipMM, got, test.Want)
			}
		})
	}
}

// TestBucketForWind picks the wind bucket on strong gusts.
func TestBucketForWind(t *testing.T) {
	t.Parallel()
	f := bankForecast("Clear", 20, true)
	f.Current.WindGustKph = 60
	if got := bucketFor(f); got != bucketWind {
		t.Errorf("bucketFor windy = %q, want %q", got, bucketWind)
	}
}

// TestTemplateVoicerSpeak confirms every bucket and level yields a filled line
// and briefing with no unrendered placeholders.
func TestTemplateVoicerSpeak(t *testing.T) {
	t.Parallel()
	v := NewTemplateVoicer()
	fixtures := map[voiceBucket]Forecast{
		bucketStorm:      bankForecast("Thunderstorm", 25, true),
		bucketSnow:       bankForecast("Snow", -2, true),
		bucketRain:       bankForecast("Rain", 20, true),
		bucketDrizzle:    bankForecast("Drizzle", 18, true),
		bucketFog:        bankForecast("Fog", 12, true),
		bucketHot:        bankForecast("Clear", 41, true),
		bucketCold:       bankForecast("Clear", -8, true),
		bucketOvercast:   bankForecast("Overcast", 20, true),
		bucketPartly:     bankForecast("Partly cloudy", 22, true),
		bucketClearDay:   bankForecast("Clear", 22, true),
		bucketClearNight: bankForecast("Clear", 22, false),
	}
	windy := bankForecast("Clear", 20, true)
	windy.Current.WindGustKph = 60
	fixtures[bucketWind] = windy

	levels := []VoiceLevel{LevelBonxie, LevelPlain}
	for bucket, f := range fixtures {
		for _, level := range levels {
			got, err := v.Speak(context.Background(), f, VoiceOpts{Level: level})
			if err != nil {
				t.Fatalf("%s/%s: %v", bucket, level, err)
			}
			if got.Line == "" || got.Briefing == "" {
				t.Errorf("%s/%s: empty output %+v", bucket, level, got)
			}
			if strings.Contains(got.Line, "{") || strings.Contains(got.Briefing, "{") {
				t.Errorf("%s/%s: unrendered placeholder in %+v", bucket, level, got)
			}
			if got.Art != artFor(bucket, f.Current.IsDay) {
				t.Errorf("%s/%s: art %q, want %q", bucket, level, got.Art, artFor(bucket, f.Current.IsDay))
			}
			if level == LevelBonxie && len(got.Line) > 140 {
				t.Errorf("%s/%s: line over 140 characters: %q", bucket, level, got.Line)
			}
		}
	}
}

// TestTemplateVoicerUnits renders Fahrenheit when imperial is requested.
func TestTemplateVoicerUnits(t *testing.T) {
	t.Parallel()
	v := NewTemplateVoicer()
	f := bankForecast("Clear", 41, true)
	got, err := v.Speak(context.Background(), f, VoiceOpts{Level: LevelPlain, Imperial: true})
	if err != nil {
		t.Fatalf("Speak: %v", err)
	}
	if !strings.Contains(got.Line+got.Briefing, "106°") {
		t.Errorf("imperial output missing 106°: %+v", got)
	}
}

// TestTemplateVoicerDeterministic returns the same pick for the same day.
func TestTemplateVoicerDeterministic(t *testing.T) {
	t.Parallel()
	v := NewTemplateVoicer()
	f := bankForecast("Rain", 20, true)
	a, err := v.Speak(context.Background(), f, VoiceOpts{Level: LevelBonxie})
	if err != nil {
		t.Fatalf("first: %v", err)
	}
	b, err := v.Speak(context.Background(), f, VoiceOpts{Level: LevelBonxie})
	if err != nil {
		t.Fatalf("second: %v", err)
	}
	if a.Line != b.Line || a.Briefing != b.Briefing {
		t.Errorf("outputs differ for identical input: %q vs %q", a.Line, b.Line)
	}
}

// TestForecastContext reports the shape of the week from daily highs and
// precipitation probability, in priority order.
func TestForecastContext(t *testing.T) {
	t.Parallel()
	tests := []struct {
		WantResult string
		Daily      []DailyPoint
	}{{ // Test 0: Three-day heat streak wins first.
		Daily: []DailyPoint{
			{HighC: 34}, {HighC: 33}, {HighC: 32}, {HighC: 20},
		},
		WantResult: "That's 3 straight in the heat.",
	}, { // Test 1: Today is the strict week peak.
		Daily: []DailyPoint{
			{HighC: 28}, {HighC: 24}, {HighC: 22}, {HighC: 20},
		},
		WantResult: "Today is the hottest of the week.",
	}, { // Test 2: Cooling trend when no peak or streak.
		Daily: []DailyPoint{
			{HighC: 24}, {HighC: 20},
		},
		WantResult: "Cooler tomorrow.",
	}, { // Test 3: Wet stretch over the next five days.
		Daily: []DailyPoint{
			{HighC: 22, PrecipProb: 60}, {HighC: 22, PrecipProb: 55},
			{HighC: 22, PrecipProb: 70}, {HighC: 22, PrecipProb: 10},
			{HighC: 22, PrecipProb: 20},
		},
		WantResult: "A wet stretch ahead, 3 of the next five.",
	}, { // Test 4: Mild, unremarkable week returns nothing.
		Daily: []DailyPoint{
			{HighC: 22, PrecipProb: 10}, {HighC: 23, PrecipProb: 10},
			{HighC: 22, PrecipProb: 20}, {HighC: 21, PrecipProb: 15},
		},
		WantResult: "",
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			got := forecastContext(Forecast{Daily: test.Daily}, false)
			if diff := cmp.Diff(test.WantResult, got); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestEventLine reads the weather at the next calendar event, matching the
// closest hourly point and leading with the hazard or extreme.
func TestEventLine(t *testing.T) {
	t.Parallel()
	base := int64(1_600_000_000)
	hourly := []HourlyPoint{
		{Time: time.Unix(base, 0), Condition: "Clear", TempC: 34, ApparentTempC: 35},
		{Time: time.Unix(base+3600, 0), Condition: "Light rain", TempC: 20, ApparentTempC: 21},
		{Time: time.Unix(base+7200, 0), Condition: "Clear", TempC: 24, ApparentTempC: 24},
	}
	tests := []struct {
		WantResult string
		Opts       VoiceOpts
	}{{ // Test 0: Matches a hot hour.
		Opts: VoiceOpts{
			EventTitle: "Pickup", EventWhen: "3 PM", EventEpoch: base + 300,
		},
		WantResult: "Pickup, 3 PM: hot, 35°, water for it.",
	}, { // Test 1: Matches a rainy hour.
		Opts: VoiceOpts{
			EventTitle: "Walk", EventWhen: "4 PM", EventEpoch: base + 3600,
		},
		WantResult: "Walk, 4 PM: wet, bring cover.",
	}, { // Test 2: Empty title yields nothing.
		Opts: VoiceOpts{
			EventTitle: "", EventWhen: "3 PM", EventEpoch: base + 300,
		},
		WantResult: "",
	}, { // Test 3: Epoch far from any hour yields nothing.
		Opts: VoiceOpts{
			EventTitle: "Late", EventWhen: "9 PM", EventEpoch: base + 100000,
		},
		WantResult: "",
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			f := Forecast{Hourly: hourly}
			got := eventLine(f, test.Opts)
			if diff := cmp.Diff(test.WantResult, got); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestCondPhrase turns condition names into sentence-ready phrases.
func TestCondPhrase(t *testing.T) {
	t.Parallel()
	tests := []struct {
		In   string
		Want string
	}{
		{In: "Clear", Want: "clear skies"},                 // Test 0: Clear gains skies.
		{In: "Mainly clear", Want: "mainly clear skies"},   // Test 1: Mainly clear.
		{In: "Partly cloudy", Want: "partly cloudy skies"}, // Test 2: Cloudy.
		{In: "Overcast", Want: "overcast skies"},           // Test 3: Overcast.
		{In: "Light rain", Want: "light rain"},             // Test 4: Rain passes through.
		{In: "Thunderstorm", Want: "thunderstorms"},        // Test 5: Storms pluralize.
		{In: "Fog", Want: "fog"},                           // Test 6: Fog passes through.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if got := condPhrase(test.In); got != test.Want {
				t.Errorf("condPhrase(%q) = %q, want %q", test.In, got, test.Want)
			}
		})
	}
}

// TestRareFor gives each rationed line exactly one day in its cycle, keeps it
// under 140 characters, and never lends it to another voice.
func TestRareFor(t *testing.T) {
	t.Parallel()
	start := time.Date(2026, 12, 4, 15, 0, 0, 0, time.UTC)
	for bucket, rares := range bonxieRare {
		if len(rares) != 1 {
			t.Fatalf("%s: the cycle test assumes one rare line per bucket, got %d", bucket, len(rares))
		}
		r := rares[0]
		hits := 0
		for d := 0; d < r.every; d++ {
			f := Forecast{
				Location: Location{Lat: 30.27, Lon: -97.74},
				Current:  Current{Time: start.AddDate(0, 0, d)},
			}
			if got, ok := rareFor(bucket, f); ok {
				hits++
				if got != r.text {
					t.Errorf("%s: day %d gave %q, want %q", bucket, d, got, r.text)
				}
			}
		}
		if hits != 1 {
			t.Errorf("%s: %d days of %d used the rare line, want 1", bucket, hits, r.every)
		}
		rendered := renderVoice(r.text, voiceVals(bankForecast("Clear", -40, true), true))
		if len(rendered) > 140 {
			t.Errorf("%s: rare line over 140 characters: %q", bucket, rendered)
		}
	}

	f := bankForecast("Fog", 12, true)
	for d := 0; d < 21; d++ {
		f.Current.Time = start.AddDate(0, 0, d)
		got, err := NewTemplateVoicer().Speak(context.Background(), f, VoiceOpts{Level: LevelPlain})
		if err != nil {
			t.Fatalf("Speak: %v", err)
		}
		if strings.Contains(got.Line, "sea stack") {
			t.Errorf("plain voice used a Bonxie story: %q", got.Line)
		}
	}
}

// TestRainAhead reads the rain chance from the hours still to come.
func TestRainAhead(t *testing.T) {
	t.Parallel()
	now := time.Date(2026, 12, 6, 23, 50, 0, 0, time.UTC)
	hour := func(offset time.Duration, prob int) HourlyPoint {
		return HourlyPoint{Time: now.Truncate(time.Hour).Add(offset), PrecipProb: prob}
	}
	tests := []struct {
		Hourly     []HourlyPoint
		Daily      []DailyPoint
		WantResult int
	}{{ // Test 0: Rain earlier in the day does not count once its hour ends.
		Hourly:     []HourlyPoint{hour(-3*time.Hour, 90), hour(0, 5), hour(time.Hour, 10)},
		Daily:      []DailyPoint{{PrecipProb: 57}},
		WantResult: 10,
	}, { // Test 1: The hour under way counts.
		Hourly:     []HourlyPoint{hour(0, 40), hour(time.Hour, 10)},
		Daily:      []DailyPoint{{PrecipProb: 57}},
		WantResult: 40,
	}, { // Test 2: Hours past the window do not count.
		Hourly:     []HourlyPoint{hour(time.Hour, 0), hour(13*time.Hour, 80)},
		Daily:      []DailyPoint{{PrecipProb: 57}},
		WantResult: 0,
	}, { // Test 3: No hours falls back to today's chance.
		Daily:      []DailyPoint{{PrecipProb: 57}},
		WantResult: 57,
	}, { // Test 4: No hours and no days is no rain.
		WantResult: 0,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			f := Forecast{Current: Current{Time: now}, Hourly: test.Hourly, Daily: test.Daily}
			if diff := cmp.Diff(test.WantResult, rainAhead(f)); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestVoiceValsTrend names the high as a target only while it is still ahead.
func TestVoiceValsTrend(t *testing.T) {
	t.Parallel()
	tests := []struct {
		TempC     float64
		HighC     float64
		Imperial  bool
		WantTrend string
	}{{ // Test 0: The high is still ahead.
		TempC: 25.6, HighC: 27.8, Imperial: true, WantTrend: "heading for 82°",
	}, { // Test 1: Already at the high, as Austin read 65° under a 65° high.
		TempC: 18.3, HighC: 18.4, Imperial: true, WantTrend: "as warm as it gets today",
	}, { // Test 2: Above the forecast high.
		TempC: 20, HighC: 19, Imperial: false, WantTrend: "as warm as it gets today",
	}, { // Test 3: Equal in Celsius though not in Fahrenheit.
		TempC: 18.2, HighC: 18.4, Imperial: false, WantTrend: "as warm as it gets today",
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			f := bankForecast("Clear", test.TempC, true)
			f.Current.TempC = test.TempC
			f.Daily[0].HighC = test.HighC
			got := voiceVals(f, test.Imperial)["{trend}"]
			if diff := cmp.Diff(test.WantTrend, got); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
			line := renderVoice("Sunny and {temp}, {trend}.", voiceVals(f, test.Imperial))
			if strings.Contains(line, "{") {
				t.Errorf("unfilled placeholder in %q", line)
			}
		})
	}
}
