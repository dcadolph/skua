// Package skuacore exposes Skua's keyless weather aggregation as flat,
// gomobile-compatible functions. Each function takes primitive parameters,
// runs a provider on device with a bounded timeout, and returns the JSON
// encoding of the normalized result so a Swift caller can decode it directly.
package skuacore

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/dcadolph/skua"
)

// callTimeout bounds each on-device provider call so a slow network never
// hangs the caller.
const callTimeout = 12 * time.Second

// commitMark precedes the commit in the built core, so ios/core.sh can find it.
const commitMark = "skuacore-commit:"

// commit is the mark and the commit the core was built from. The linker sets it
// in ios/core.sh, and it is empty in any other build.
var commit string

// Commit returns the commit the core was built from, or an empty string when
// the build was not stamped.
func Commit() string {
	return strings.TrimPrefix(commit, commitMark)
}

// newContext returns a background context with the standard call timeout and
// its cancel function.
func newContext() (context.Context, context.CancelFunc) {
	return context.WithTimeout(context.Background(), callTimeout)
}

// marshal encodes v as compact JSON and returns it as a string.
func marshal(v any) (string, error) {
	b, err := json.Marshal(v)
	if err != nil {
		return "", err
	}
	return string(b), nil
}

// Forecast returns the normalized forecast for the coordinate as JSON.
func Forecast(lat, lon float64) (string, error) {
	ctx, cancel := newContext()
	defer cancel()
	res, err := skua.NewOpenMeteo().Forecast(ctx, skua.Location{Lat: lat, Lon: lon})
	if err != nil {
		return "", err
	}
	return marshal(res)
}

// AirQuality returns current air quality for the coordinate as JSON.
func AirQuality(lat, lon float64) (string, error) {
	ctx, cancel := newContext()
	defer cancel()
	res, err := skua.NewOpenMeteoAir().AirQuality(ctx, skua.Location{Lat: lat, Lon: lon})
	if err != nil {
		return "", err
	}
	return marshal(res)
}

// Marine returns current coastal sea state for the coordinate as JSON.
func Marine(lat, lon float64) (string, error) {
	ctx, cancel := newContext()
	defer cancel()
	res, err := skua.NewOpenMeteoMarine().Marine(ctx, skua.Location{Lat: lat, Lon: lon})
	if err != nil {
		return "", err
	}
	return marshal(res)
}

// Aurora returns the current planetary Kp and aurora visibility for the
// coordinate as JSON.
func Aurora(lat, lon float64) (string, error) {
	ctx, cancel := newContext()
	defer cancel()
	res, err := skua.NewSWPCAurora().Aurora(ctx, skua.Location{Lat: lat, Lon: lon})
	if err != nil {
		return "", err
	}
	return marshal(res)
}

// Radar returns the current radar frame set as JSON. Radar is global, so it
// takes no coordinate.
func Radar() (string, error) {
	ctx, cancel := newContext()
	defer cancel()
	res, err := skua.NewRainViewer().Radar(ctx)
	if err != nil {
		return "", err
	}
	return marshal(res)
}

// Alerts returns the active weather alerts for the coordinate as JSON.
func Alerts(lat, lon float64) (string, error) {
	ctx, cancel := newContext()
	defer cancel()
	res, err := skua.NewNWSAlerts().Alerts(ctx, skua.Location{Lat: lat, Lon: lon})
	if err != nil {
		return "", err
	}
	return marshal(res)
}

// Tides returns coastal high and low water for the coordinate as JSON.
func Tides(lat, lon float64) (string, error) {
	ctx, cancel := newContext()
	defer cancel()
	res, err := skua.NewNOAATides().Tides(ctx, skua.Location{Lat: lat, Lon: lon})
	if err != nil {
		return "", err
	}
	return marshal(res)
}

// Lightning returns near-term storm and strike risk for the coordinate as JSON.
func Lightning(lat, lon float64) (string, error) {
	ctx, cancel := newContext()
	defer cancel()
	res, err := skua.NewOpenMeteoLightning().Lightning(ctx, skua.Location{Lat: lat, Lon: lon})
	if err != nil {
		return "", err
	}
	return marshal(res)
}

// wildlife caches reports in memory and in the app's caches folder, so a
// reload every few minutes, or a fresh launch, asks iNaturalist at most once
// every few hours per place. Months of reports keep a month on disk.
var wildlife = skua.NewCachingWildlifeProvider( //nolint:gochecknoglobals // Shared cache.
	skua.NewINaturalist(skua.WithINaturalistSeasonDir(cacheDir())), skua.WithWildlifeDir(cacheDir()))

// cacheDir is the core's folder in the user's caches, inside the app's sandbox
// on iOS and the Mac, or empty when there is none, which keeps caches in
// memory only.
func cacheDir() string {
	dir, err := os.UserCacheDir()
	if err != nil {
		return ""
	}
	return filepath.Join(dir, "skua")
}

// legacyOnce runs the clear-out of old bird lists once per launch.
var legacyOnce sync.Once //nolint:gochecknoglobals // Once per process.

// removeLegacyBirds deletes the bird lists an earlier build kept in dir, which
// the wildlife lists replace.
func removeLegacyBirds(dir string) {
	if dir == "" {
		return
	}
	names, err := filepath.Glob(filepath.Join(dir, "birds_*.json"))
	if err != nil {
		return
	}
	for _, name := range names {
		_ = os.Remove(name)
	}
}

// Wildlife returns the wildlife reported near the coordinate as JSON: birds
// over the past week and mammals, reptiles, amphibians, butterflies, and
// dragonflies over the past month, with the creature of the day. Date is the
// place's calendar date as YYYY-MM-DD, so the creature of the day turns over
// at the place's midnight.
func Wildlife(lat, lon float64, date string) (string, error) {
	legacyOnce.Do(func() { removeLegacyBirds(cacheDir()) })
	day, err := time.Parse(time.DateOnly, date)
	if err != nil {
		return "", fmt.Errorf("%w: parse date: %w", skua.ErrProvider, err)
	}
	ctx, cancel := newContext()
	defer cancel()
	res, err := wildlife.Wildlife(ctx, skua.Location{Lat: lat, Lon: lon}, day)
	if err != nil {
		return "", err
	}
	return marshal(res)
}

// Fact returns the fact of the day for the calendar date as JSON. Month and
// day are the one-based calendar month and day of month.
func Fact(month, day int) (string, error) {
	ctx, cancel := newContext()
	defer cancel()
	res, err := skua.NewCachingFactProvider(skua.NewWikipediaFacts()).Fact(ctx, month, day)
	if err != nil {
		return "", err
	}
	return marshal(res)
}

// decodeForecast unmarshals the forecast JSON the app is showing.
func decodeForecast(forecastJSON string) (skua.Forecast, error) {
	var fc skua.Forecast
	if err := json.Unmarshal([]byte(forecastJSON), &fc); err != nil {
		return skua.Forecast{}, fmt.Errorf("%w: decode forecast: %w", skua.ErrProvider, err)
	}
	return fc, nil
}

// HourArt names Bonxie's picture for one forecast hour, empty for a storm,
// by the rules her picture for now follows. isDay says whether the hour falls
// in daylight.
func HourArt(condition string, apparentC, precipMM, windKph, gustKph float64, isDay bool) string {
	return skua.HourArt(skua.HourlyPoint{
		Condition: condition, ApparentTempC: apparentC, PrecipMM: precipMM,
		WindKph: windKph, WindGustKph: gustKph,
	}, isDay)
}

// Changes compares today in the current forecast with the same day in the
// previous one and returns the moves worth showing as JSON, an empty list when
// there is no previous forecast or nothing moved enough.
func Changes(forecastJSON, previousJSON string) (string, error) {
	fc, err := decodeForecast(forecastJSON)
	if err != nil {
		return "", err
	}
	if previousJSON == "" {
		return "[]", nil
	}
	prev, err := decodeForecast(previousJSON)
	if err != nil {
		return "", err
	}
	changes := skua.ForecastChanges(prev, fc)
	if changes == nil {
		changes = []skua.ForecastChange{}
	}
	return marshal(changes)
}

// Correction phrases the biggest move in today's forecast since an earlier one
// from today, named by since like "the 7:10 AM forecast", spoken in imperial or
// metric. It returns an empty string when nothing moved enough or there is no
// earlier forecast.
func Correction(forecastJSON, earlierJSON, since, units string) (string, error) {
	fc, err := decodeForecast(forecastJSON)
	if err != nil {
		return "", err
	}
	if earlierJSON == "" {
		return "", nil
	}
	earlier, err := decodeForecast(earlierJSON)
	if err != nil {
		return "", err
	}
	return skua.ChangeLine(skua.ForecastChanges(earlier, fc), units == "imperial", since), nil
}

// History returns the last month of daily and hourly weather for the coordinate
// as JSON, for the voice to read streaks, firsts, and pressure changes from.
func History(lat, lon float64) (string, error) {
	ctx, cancel := newContext()
	defer cancel()
	res, err := skua.NewOpenMeteoHistory().History(ctx, skua.Location{Lat: lat, Lon: lon})
	if err != nil {
		return "", err
	}
	return marshal(res)
}

// Voice returns the skua's spoken line and briefing for the forecast as JSON.
// The forecast is the JSON the app is already showing, so the voice never
// disagrees with the screen. The previous forecast is the last one shown on an
// earlier day, or empty, and lets the voice say what changed since. The history
// is the JSON from History, or empty, in which case the voice skips its notebook
// facts. The level picks the register and units of "imperial" speaks Fahrenheit
// and miles. It uses the built-in line bank, which needs no key and makes no
// network call.
func Voice(forecastJSON, previousJSON, historyJSON, level, units, eventTitle, eventWhen string,
	eventEpoch int64) (string, error) {
	fc, err := decodeForecast(forecastJSON)
	if err != nil {
		return "", err
	}
	var prev *skua.Forecast
	if previousJSON != "" {
		p, err := decodeForecast(previousJSON)
		if err != nil {
			return "", err
		}
		prev = &p
	}
	var hist skua.History
	if historyJSON != "" {
		if err := json.Unmarshal([]byte(historyJSON), &hist); err != nil {
			return "", fmt.Errorf("%w: decode history: %w", skua.ErrProvider, err)
		}
	}
	opts := skua.VoiceOpts{
		Previous:   prev,
		History:    hist,
		Level:      skua.ParseVoiceLevel(level),
		EventTitle: eventTitle,
		EventWhen:  eventWhen,
		EventEpoch: eventEpoch,
		Imperial:   units == "imperial",
	}
	v, err := skua.NewTemplateVoicer().Speak(context.Background(), fc, opts)
	if err != nil {
		return "", err
	}
	return marshal(v)
}

// FieldNotes returns Bonxie's field notes for the forecast as JSON, each with
// the window of hours it covers, and an empty list on an ordinary stretch. The
// history is the JSON from History, or empty. The wildlife is the JSON from
// Wildlife, or empty, which keeps every note about animals quiet. The level
// gates her rationed lines, units of "imperial" speaks Fahrenheit, and times
// are spoken at the given offset from UTC in seconds.
func FieldNotes(forecastJSON, historyJSON, wildlifeJSON, level, units string, utcOffsetSeconds int) (string, error) {
	fc, err := decodeForecast(forecastJSON)
	if err != nil {
		return "", err
	}
	opts := skua.NoteOpts{
		Imperial: units == "imperial",
		Bonxie:   skua.ParseVoiceLevel(level) == skua.LevelBonxie,
		Zone:     time.FixedZone("", utcOffsetSeconds),
	}
	if historyJSON != "" {
		if err := json.Unmarshal([]byte(historyJSON), &opts.History); err != nil {
			return "", fmt.Errorf("%w: decode history: %w", skua.ErrProvider, err)
		}
	}
	if wildlifeJSON != "" {
		var w skua.Wildlife
		if err := json.Unmarshal([]byte(wildlifeJSON), &w); err != nil {
			return "", fmt.Errorf("%w: decode wildlife: %w", skua.ErrProvider, err)
		}
		opts.Wildlife = &w
	}
	return marshal(skua.FieldNotes(fc, opts))
}

// EventNotes returns the field notes about wildlife that overlap an outdoor
// event at the shown place as JSON, an empty list for an indoor event or one
// whose coordinates fall outside the reports' radius. The notes are the JSON
// from FieldNotes. Plan kind is the kind of the user's own plan, empty for a
// calendar event. Start and end are Unix seconds. The event's coordinates are
// read only when hasCoords is true.
func EventNotes(notesJSON, title, planKind string, startEpoch, endEpoch int64, hasCoords bool,
	lat, lon, placeLat, placeLon float64) (string, error) {
	var notes []skua.FieldNote
	if err := json.Unmarshal([]byte(notesJSON), &notes); err != nil {
		return "", fmt.Errorf("%w: decode notes: %w", skua.ErrProvider, err)
	}
	e := skua.CalendarEvent{
		Title:    title,
		PlanKind: planKind,
		Start:    time.Unix(startEpoch, 0).UTC(),
		End:      time.Unix(endEpoch, 0).UTC(),
	}
	if hasCoords {
		e.Location = &skua.Location{Lat: lat, Lon: lon}
	}
	return marshal(skua.EventNotes(e, skua.Location{Lat: placeLat, Lon: placeLon}, notes))
}

// WarningVoice returns the flat line for the most severe active warning as
// JSON, the same in every voice, or an empty string when no warning is active.
// The alerts are the JSON from Alerts, and the end time is spoken at the given
// offset from UTC in seconds.
func WarningVoice(alertsJSON string, utcOffsetSeconds int) (string, error) {
	var a skua.Alerts
	if err := json.Unmarshal([]byte(alertsJSON), &a); err != nil {
		return "", fmt.Errorf("%w: decode alerts: %w", skua.ErrProvider, err)
	}
	v, ok := skua.WarningVoice(a, time.FixedZone("", utcOffsetSeconds))
	if !ok {
		return "", nil
	}
	return marshal(v)
}
