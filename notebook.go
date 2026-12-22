package skua

import (
	"fmt"
	"math"
	"time"
)

// Notebook thresholds. A fact is only worth a line when it clears one of these.
const (
	// realRainMM is the daily total that counts as real rain, about 0.04 inches.
	realRainMM = 1.0
	// firstRainMinDry is the dry run, in days, that makes the next rain notable.
	firstRainMinDry = 7
	// hotHighC is the 90 degree Fahrenheit high that marks a hot day.
	hotHighC = 32.2
	// heatBreakMinRun is the hot run, in days, that makes the first cooler day notable.
	heatBreakMinRun = 5
	// pressureSwingHPa is the 24-hour pressure change worth mentioning.
	pressureSwingHPa = 6
	// recordMinDays is how far back a coolest or warmest mark must reach.
	recordMinDays = 10
	// monthDays is the shortest record that can be called a month.
	monthDays = 28
	// freezeC is the low at or below which a morning counts as a freeze.
	freezeC = 0.0
	// dryStreakMinDays is the length a dry stretch reaches before it is counted aloud.
	dryStreakMinDays = 14
	// daylightMinMinutes is the weekly daylight change worth mentioning.
	daylightMinMinutes = 5
)

// notebook holds what the fact rules read: the forecast on screen and the recent
// record, split into past days and today.
type notebook struct {
	// f is the forecast the screen is showing.
	f Forecast
	// h is the recent record, ending with today.
	h History
	// past is every recorded day before today, oldest first.
	past []HistoryDay
	// today is the forecast's first day.
	today DailyPoint
	// imperial reports whether temperatures are spoken in Fahrenheit.
	imperial bool
}

// notebookFact returns the single most notable fact from the recent record, or an
// empty string when nothing clears its threshold. Rules run in priority order.
func notebookFact(f Forecast, h History, imperial bool) string {
	if len(h.Days) < 2 || len(f.Daily) == 0 {
		return ""
	}
	n := notebook{f: f, h: h, past: h.Days[:len(h.Days)-1], today: f.Daily[0], imperial: imperial}
	rules := []func() string{
		n.firstFreeze, n.firstRain, n.heatBreak, n.pressureSwing, n.coolestMorning, n.warmestDay,
		n.dryStreak, n.daylightShift,
	}
	for _, rule := range rules {
		if fact := rule(); fact != "" {
			return fact
		}
	}
	return ""
}

// wetToday reports whether today brings real rain or it is raining right now.
func (n notebook) wetToday() bool {
	return n.today.PrecipSumMM >= realRainMM || n.f.Current.PrecipMM >= rainRateMM
}

// dryRun counts the most recent past days in a row without real rain.
func (n notebook) dryRun() int {
	run := 0
	for i := len(n.past) - 1; i >= 0 && n.past[i].PrecipSumMM < realRainMM; i-- {
		run++
	}
	return run
}

// span phrases a count of days. When the whole record was searched it says how
// far the record reaches, in whole months, since the run may go back further.
func (n notebook) span(days int) string {
	if days < len(n.past) || len(n.past) < monthDays {
		return fmt.Sprintf("%d days", days)
	}
	switch months := len(n.past) / 30; {
	case months >= 3:
		return "at least three months"
	case months == 2:
		return "at least two months"
	default:
		return "at least a month"
	}
}

// firstFreeze notes a freezing morning when none appears anywhere in a record of
// a month or more, naming the month the record starts in.
func (n notebook) firstFreeze() string {
	if n.today.LowC > freezeC || len(n.past) < monthDays {
		return ""
	}
	for _, d := range n.past {
		if d.LowC <= freezeC {
			return ""
		}
	}
	return fmt.Sprintf("First freeze since at least %s.", n.past[0].Date.Month())
}

// firstRain notes the first real rain after a dry week or more.
func (n notebook) firstRain() string {
	run := n.dryRun()
	if !n.wetToday() || run < firstRainMinDry {
		return ""
	}
	return fmt.Sprintf("First real rain in %s.", n.span(run))
}

// heatBreak notes the first day under 90 after a hot run.
func (n notebook) heatBreak() string {
	run := 0
	for i := len(n.past) - 1; i >= 0 && n.past[i].HighC >= hotHighC; i-- {
		run++
	}
	if run < heatBreakMinRun || n.today.HighC >= hotHighC {
		return ""
	}
	mark := "90°"
	if !n.imperial {
		mark = "32°"
	}
	return fmt.Sprintf("First day under %s in %s.", mark, n.span(run))
}

// pressureSwing notes a large 24-hour change in sea-level pressure, read from
// one series so station and sea-level readings never mix.
func (n notebook) pressureSwing() string {
	now := n.f.Current.Time
	if now.IsZero() {
		return ""
	}
	cur, okCur := pressureNear(n.h.Hours, now)
	prev, okPrev := pressureNear(n.h.Hours, now.Add(-24*time.Hour))
	if !okCur || !okPrev {
		return ""
	}
	delta := int(math.Round(cur - prev))
	switch {
	case delta <= -pressureSwingHPa:
		return fmt.Sprintf("Pressure down %d millibars since this time yesterday.", -delta)
	case delta >= pressureSwingHPa:
		return fmt.Sprintf("Pressure up %d millibars since this time yesterday.", delta)
	}
	return ""
}

// pressureNear returns the pressure of the hour closest to t, if one falls
// within ninety minutes of it.
func pressureNear(hours []HistoryHour, t time.Time) (float64, bool) {
	best, found := time.Duration(0), false
	var p float64
	for _, h := range hours {
		gap := h.Time.Sub(t).Abs()
		if !found || gap < best {
			best, p, found = gap, h.PressureHPa, true
		}
	}
	return p, found && best <= 90*time.Minute
}

// coolestMorning notes today's low when no recent day went lower.
func (n notebook) coolestMorning() string {
	days := 0
	for i := len(n.past) - 1; i >= 0 && n.past[i].LowC > n.today.LowC; i-- {
		days++
	}
	if days < recordMinDays {
		return ""
	}
	return fmt.Sprintf("Coolest morning in %s.", n.span(days))
}

// warmestDay notes today's high when no recent day went higher.
func (n notebook) warmestDay() string {
	days := 0
	for i := len(n.past) - 1; i >= 0 && n.past[i].HighC < n.today.HighC; i-- {
		days++
	}
	if days < recordMinDays {
		return ""
	}
	return fmt.Sprintf("Warmest day in %s.", n.span(days))
}

// dryStreak counts a long dry stretch aloud, once a week, so it never nags.
func (n notebook) dryStreak() string {
	if n.wetToday() {
		return ""
	}
	days := n.dryRun() + 1
	if days < dryStreakMinDays || days%7 != 0 {
		return ""
	}
	return fmt.Sprintf("%d days now without real rain.", days)
}

// daylightShift compares today's daylight with a week ago, on Sundays only, the
// way a weekly log entry would.
func (n notebook) daylightShift() string {
	days := n.h.Days
	if len(days) < 8 {
		return ""
	}
	today, weekAgo := days[len(days)-1], days[len(days)-8]
	if today.Date.Weekday() != time.Sunday || today.DaylightSec == 0 || weekAgo.DaylightSec == 0 {
		return ""
	}
	minutes := int(math.Round((today.DaylightSec - weekAgo.DaylightSec) / 60))
	switch {
	case minutes >= daylightMinMinutes:
		return fmt.Sprintf("%d more minutes of daylight than a week ago.", minutes)
	case minutes <= -daylightMinMinutes:
		return fmt.Sprintf("%d fewer minutes of daylight than a week ago.", -minutes)
	}
	return ""
}
