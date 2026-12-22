package skua

import (
	"fmt"
	"math"
	"time"
)

// Change kinds, in the order the voice prefers them.
const (
	// ChangeRainArrival is a shift in when today's rain is due.
	ChangeRainArrival = "rainArrival"
	// ChangeRainChance is a shift in today's chance of rain.
	ChangeRainChance = "rainChance"
	// ChangeHigh is a shift in today's high.
	ChangeHigh = "high"
)

// Change thresholds. Smaller moves are forecast noise.
const (
	// changeHighC is the shift in today's high worth mentioning, about 5 degrees Fahrenheit.
	changeHighC = 3.0
	// changeRainPoints is the shift in rain chance worth mentioning, in percentage points.
	changeRainPoints = 25
	// changeArrival is the shift in rain arrival worth mentioning.
	changeArrival = 2 * time.Hour
	// wetHourProb is the hourly rain chance at which rain counts as due.
	wetHourProb = 50
)

// ForecastChange is one way today's forecast moved since an earlier forecast.
type ForecastChange struct {
	// Kind is one of the Change constants.
	Kind string `json:"kind"`
	// Was is the earlier value: Celsius for a high, percent for a rain chance,
	// and Unix seconds for a rain arrival.
	Was float64 `json:"was"`
	// Now is the current value, in the same unit as Was.
	Now float64 `json:"now"`
}

// ForecastChanges compares today in cur with the same day in prev and returns
// the moves that clear their thresholds, most useful first. It returns nothing
// when prev does not cover today.
func ForecastChanges(prev, cur Forecast) []ForecastChange {
	if len(cur.Daily) == 0 {
		return nil
	}
	today := cur.Daily[0]
	was, ok := dayOf(prev, today.Date)
	if !ok {
		return nil
	}
	var out []ForecastChange
	wasAt, nowAt := firstWetHour(prev, today.Date), firstWetHour(cur, today.Date)
	if !wasAt.IsZero() && !nowAt.IsZero() && nowAt.Sub(wasAt).Abs() >= changeArrival {
		out = append(out, ForecastChange{
			Kind: ChangeRainArrival, Was: float64(wasAt.Unix()), Now: float64(nowAt.Unix()),
		})
	}
	if diff := today.PrecipProb - was.PrecipProb; diff >= changeRainPoints || diff <= -changeRainPoints {
		out = append(out, ForecastChange{
			Kind: ChangeRainChance, Was: float64(was.PrecipProb), Now: float64(today.PrecipProb),
		})
	}
	if math.Abs(today.HighC-was.HighC) >= changeHighC {
		out = append(out, ForecastChange{Kind: ChangeHigh, Was: was.HighC, Now: today.HighC})
	}
	return out
}

// dayOf finds the day in f that starts at the same instant as date.
func dayOf(f Forecast, date time.Time) (DailyPoint, bool) {
	for _, d := range f.Daily {
		if d.Date.Equal(date) {
			return d, true
		}
	}
	return DailyPoint{}, false
}

// firstWetHour returns the first hour of the day starting at date whose rain
// chance reaches wetHourProb, or the zero time when none does.
func firstWetHour(f Forecast, date time.Time) time.Time {
	end := date.Add(24 * time.Hour)
	for _, h := range f.Hourly {
		if !h.Time.Before(date) && h.Time.Before(end) && h.PrecipProb >= wetHourProb {
			return h.Time
		}
	}
	return time.Time{}
}

// sinceYesterday names yesterday's forecast in a change line.
const sinceYesterday = "yesterday's forecast"

// ChangeLine phrases the most useful change against the earlier forecast named
// by since, such as "yesterday's forecast" or "the 7:10 AM forecast", or returns
// an empty string when nothing moved enough. Times are spoken as shifts, not
// clock times, so the line never depends on a time zone.
func ChangeLine(changes []ForecastChange, imperial bool, since string) string {
	if len(changes) == 0 {
		return ""
	}
	c := changes[0]
	switch c.Kind {
	case ChangeRainArrival:
		hours := int(math.Round(math.Abs(c.Now-c.Was) / 3600))
		dir := "earlier"
		if c.Now > c.Was {
			dir = "later"
		}
		return fmt.Sprintf("Rain now due about %d hours %s than %s.", hours, dir, since)
	case ChangeRainChance:
		dir := "up"
		if c.Now < c.Was {
			dir = "down"
		}
		return fmt.Sprintf("Today's rain chance %s from %d%% to %d%% since %s.",
			dir, int(c.Was), int(c.Now), since)
	case ChangeHigh:
		dir := "up"
		if c.Now < c.Was {
			dir = "down"
		}
		shift, high := math.Abs(c.Now-c.Was), c.Now
		if imperial {
			shift, high = shift*1.8, high*1.8+32
		}
		return fmt.Sprintf("The high came %s %d° since %s, to %d°.",
			dir, int(math.Round(shift)), since, int(math.Round(high)))
	}
	return ""
}
