package skua

import (
	"fmt"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var (
	// wxPrecip matches a present weather group that has precipitation falling at the station.
	// Blowing and drifting snow and weather in the vicinity do not count.
	wxPrecip = regexp.MustCompile(`^[-+]?(?:SH|TS|FZ)?(?:DZ|RA|SN|SG|IC|PL|GR|GS|UP)+$`)
	// rmkPrecip matches a remark giving the times precipitation began and ended, e.g. RAB15E42.
	rmkPrecip = regexp.MustCompile(`^(?:SH|FZ|TS)?(?:DZ|RA|SN|SG|IC|PL|GR|GS|UP)+((?:[BE]\d{2}(?:\d{2})?)+)$`)
	// rmkTime matches one begin or end time inside a remark.
	rmkTime = regexp.MustCompile(`([BE])(\d{4}|\d{2})`)
	// rmkHourly matches the hourly precipitation remark in hundredths of an inch.
	rmkHourly = regexp.MustCompile(`^P(\d{4})$`)
	// obsStamp matches the day, hour, and minute of the observation.
	obsStamp = regexp.MustCompile(`^(\d{2})(\d{2})(\d{2})Z$`)
)

// metarReport is what one station report says about precipitation.
type metarReport struct {
	// At is when the station observed.
	At time.Time
	// Wet reports whether precipitation fell at the station when it observed.
	Wet bool
	// Events are the precipitation begin and end times the remarks give.
	Events []rainEvent
	// HourlyHundredths is the precipitation since the last hourly report in hundredths of an
	// inch, zero for none or a trace, and -1 when the report does not say.
	HourlyHundredths int
}

// rainEvent is a moment precipitation began or ended at a station.
type rainEvent struct {
	// At is the moment.
	At time.Time
	// Wet is true when precipitation began and false when it ended.
	Wet bool
	// Exact is true for a time the remarks give and false for a report's own sample.
	Exact bool
}

// parseMetar reads a raw METAR or SPECI report. The report gives only the day of the month,
// so ref, a time shortly after the report, supplies the month and year.
func parseMetar(raw string, ref time.Time) (metarReport, error) {
	fields := strings.Fields(raw)
	rep := metarReport{HourlyHundredths: -1}
	stamped := false
	remarks := false
	for _, f := range fields {
		if f == "RMK" {
			remarks = true
			continue
		}
		if !stamped {
			if m := obsStamp.FindStringSubmatch(f); m != nil {
				at, err := stampTime(m[1], m[2], m[3], ref)
				if err != nil {
					return metarReport{}, fmt.Errorf("stamp %q: %w", f, err)
				}
				rep.At = at
				stamped = true
			}
			continue
		}
		if !remarks {
			if wxPrecip.MatchString(f) {
				rep.Wet = true
			}
			continue
		}
		if m := rmkHourly.FindStringSubmatch(f); m != nil {
			n, err := strconv.Atoi(m[1])
			if err != nil {
				return metarReport{}, fmt.Errorf("hourly %q: %w", f, err)
			}
			rep.HourlyHundredths = n
			continue
		}
		if m := rmkPrecip.FindStringSubmatch(f); m != nil {
			for _, t := range rmkTime.FindAllStringSubmatch(m[1], -1) {
				rep.Events = append(rep.Events, rainEvent{
					At: remarkTime(t[2], rep.At), Wet: t[1] == "B", Exact: true,
				})
			}
		}
	}
	if !stamped {
		return metarReport{}, fmt.Errorf("no observation time in %q", raw)
	}
	return rep, nil
}

// stampTime turns a report's day, hour, and minute into a time in the month of ref, or the
// month before when that day has not come yet.
func stampTime(day, hour, minute string, ref time.Time) (time.Time, error) {
	d, errD := strconv.Atoi(day)
	h, errH := strconv.Atoi(hour)
	m, errM := strconv.Atoi(minute)
	if errD != nil || errH != nil || errM != nil || d < 1 || d > 31 || h > 23 || m > 59 {
		return time.Time{}, fmt.Errorf("bad day, hour, or minute %s%s%s", day, hour, minute)
	}
	ref = ref.UTC()
	at := time.Date(ref.Year(), ref.Month(), d, h, m, 0, 0, time.UTC)
	if at.After(ref.Add(24 * time.Hour)) {
		at = time.Date(ref.Year(), ref.Month()-1, d, h, m, 0, 0, time.UTC)
	}
	return at, nil
}

// remarkTime turns a remark's minutes, or hour and minutes, into a time at or before the
// report's own time.
func remarkTime(s string, report time.Time) time.Time {
	if len(s) == 4 {
		h, _ := strconv.Atoi(s[:2])
		m, _ := strconv.Atoi(s[2:])
		at := time.Date(report.Year(), report.Month(), report.Day(), h, m, 0, 0, time.UTC)
		if at.After(report) {
			at = at.Add(-24 * time.Hour)
		}
		return at
	}
	m, _ := strconv.Atoi(s)
	at := report.Truncate(time.Hour).Add(time.Duration(m) * time.Minute)
	if at.After(report) {
		at = at.Add(-time.Hour)
	}
	return at
}
