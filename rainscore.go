package skua

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"sort"
	"time"
)

// rainHour is how far ahead a wet call speaks.
const rainHour = time.Hour

// RainCall is one line of the Mac app's rain log: the call Skua made for the next hour and
// the nearest airport's recent reports.
type RainCall struct {
	// At is when the call was made.
	At time.Time `json:"at"`
	// Outlook is the call: dry, starts, falling, or unknown.
	Outlook string `json:"outlook"`
	// Start is when a coming rain starts.
	Start *time.Time `json:"start,omitempty"`
	// Stop is when the rain stops, when the nowcast shows it.
	Stop *time.Time `json:"stop,omitempty"`
	// Through is how far a dry call reaches.
	Through *time.Time `json:"through,omitempty"`
	// Said is the call as the app words it.
	Said string `json:"said,omitempty"`
	// Station is the nearest airport and its reports, nil when none reported.
	Station *RainStation `json:"station,omitempty"`
	// Error says what failed when the call or the reports are missing.
	Error string `json:"error,omitempty"`
}

// RainStation is an airport weather station and its raw reports.
type RainStation struct {
	// ID is the station's ICAO code.
	ID string `json:"id"`
	// Km is the station's distance from the place.
	Km float64 `json:"km"`
	// Reports are the station's raw METAR and SPECI reports.
	Reports []string `json:"reports"`
}

// RainScore is how Skua's calls fared against the rain the stations reported.
type RainScore struct {
	// From and To bound the calls scored.
	From time.Time `json:"from"`
	To   time.Time `json:"to"`
	// Calls is every call in the period.
	Calls int `json:"calls"`
	// Unknown counts calls with no minute forecast to read.
	Unknown int `json:"unknown"`
	// Pending counts calls whose hour the station reports do not cover yet.
	Pending int `json:"pending"`
	// Hits counts rain calls when rain fell.
	Hits int `json:"hits"`
	// FalseAlarms counts rain calls when none fell.
	FalseAlarms int `json:"falseAlarms"`
	// Misses counts dry calls when rain fell.
	Misses int `json:"misses"`
	// CorrectDry counts dry calls when none fell.
	CorrectDry int `json:"correctDry"`
	// Caught is the share of calls with rain ahead that called it, nil before any rain.
	Caught *float64 `json:"caught"`
	// Trusted is the share of rain calls that came true, nil before any rain call.
	Trusted *float64 `json:"trusted"`
	// StartError summarizes how far off the start times of calls that came true were.
	StartError StartError `json:"startError"`
	// Wrong lists the misses and false alarms.
	Wrong []WrongCall `json:"wrong"`
}

// StartError summarizes start time errors in minutes, positive when rain came late.
type StartError struct {
	// Count is how many starts had an exact time to compare.
	Count int `json:"count"`
	// MedianMinutes is the median error.
	MedianMinutes float64 `json:"medianMinutes"`
	// MeanAbsMinutes is the mean of the errors' sizes.
	MeanAbsMinutes float64 `json:"meanAbsMinutes"`
}

// WrongCall is a call the station reports did not bear out.
type WrongCall struct {
	// At is when the call was made.
	At time.Time `json:"at"`
	// Said is the call as the app worded it.
	Said string `json:"said"`
	// Kind is miss or falseAlarm.
	Kind string `json:"kind"`
	// Station is the station that judged it.
	Station string `json:"station"`
}

// ReadRainCalls reads the rain log, one JSON call per line, skipping blank lines.
func ReadRainCalls(r io.Reader) ([]RainCall, error) {
	var out []RainCall
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 0, 64*1024), 4*1024*1024)
	line := 0
	for sc.Scan() {
		line++
		if len(sc.Bytes()) == 0 {
			continue
		}
		var c RainCall
		if err := json.Unmarshal(sc.Bytes(), &c); err != nil {
			return nil, fmt.Errorf("line %d: %w", line, err)
		}
		out = append(out, c)
	}
	if err := sc.Err(); err != nil {
		return nil, fmt.Errorf("read: %w", err)
	}
	return out, nil
}

// wetSpan is a stretch of time precipitation fell at a station.
type wetSpan struct {
	// Start and End bound the stretch.
	Start, End time.Time
	// Exact is true when the start comes from a remark's time.
	Exact bool
}

// stationTruth is what a station's reports say fell.
type stationTruth struct {
	// Spans are the wet stretches in time order.
	Spans []wetSpan
	// Latest is the newest report's time, the end of what the reports cover.
	Latest time.Time
}

// ScoreRain scores the calls made in [from, to) against the reports every call in the log
// carries, so later calls supply the truth for earlier ones.
func ScoreRain(calls []RainCall, from, to time.Time) RainScore {
	truth := stationTruths(calls)
	score := RainScore{From: from, To: to, Wrong: []WrongCall{}}
	var errs []float64
	for _, c := range calls {
		if c.At.Before(from) || !c.At.Before(to) {
			continue
		}
		score.Calls++
		wetCall := c.Outlook == "starts" || c.Outlook == "falling"
		if !wetCall && c.Outlook != "dry" {
			score.Unknown++
			continue
		}
		if c.Station == nil {
			score.Pending++
			continue
		}
		t, ok := truth[c.Station.ID]
		end := c.At.Add(rainHour)
		if c.Outlook == "dry" && c.Through != nil {
			end = *c.Through
		}
		if !ok || t.Latest.Before(end) {
			score.Pending++
			continue
		}
		span, fell := t.firstOverlap(c.At, end)
		switch {
		case wetCall && fell:
			score.Hits++
			if c.Outlook == "starts" && c.Start != nil && span.Exact {
				start := span.Start
				if start.Before(c.At) {
					start = c.At
				}
				errs = append(errs, start.Sub(*c.Start).Minutes())
			}
		case wetCall:
			score.FalseAlarms++
			score.Wrong = append(score.Wrong, WrongCall{At: c.At, Said: c.Said, Kind: "falseAlarm", Station: c.Station.ID})
		case fell:
			score.Misses++
			score.Wrong = append(score.Wrong, WrongCall{At: c.At, Said: c.Said, Kind: "miss", Station: c.Station.ID})
		default:
			score.CorrectDry++
		}
	}
	score.Caught = share(score.Hits, score.Hits+score.Misses)
	score.Trusted = share(score.Hits, score.Hits+score.FalseAlarms)
	score.StartError = startError(errs)
	return score
}

// stationTruths reads every report in the log, once each, into each station's wet stretches.
func stationTruths(calls []RainCall) map[string]stationTruth {
	type stationReports struct {
		seen    map[string]bool
		reports []metarReport
	}
	byStation := map[string]*stationReports{}
	for _, c := range calls {
		if c.Station == nil {
			continue
		}
		s := byStation[c.Station.ID]
		if s == nil {
			s = &stationReports{seen: map[string]bool{}}
			byStation[c.Station.ID] = s
		}
		for _, raw := range c.Station.Reports {
			if s.seen[raw] {
				continue
			}
			s.seen[raw] = true
			rep, err := parseMetar(raw, c.At)
			if err != nil {
				continue
			}
			s.reports = append(s.reports, rep)
		}
	}
	out := make(map[string]stationTruth, len(byStation))
	for id, s := range byStation {
		out[id] = truthOf(s.reports)
	}
	return out
}

// truthOf turns a station's reports into wet stretches. A remark's begin or end time is
// exact. A report's own weather marks the state at its time. An hourly amount with no
// stretch in its hour marks the whole hour wet, with no exact start.
func truthOf(reports []metarReport) stationTruth {
	var events []rainEvent
	var t stationTruth
	for _, r := range reports {
		events = append(events, r.Events...)
		events = append(events, rainEvent{At: r.At, Wet: r.Wet})
		if r.At.After(t.Latest) {
			t.Latest = r.At
		}
	}
	sort.SliceStable(events, func(i, j int) bool {
		if !events[i].At.Equal(events[j].At) {
			return events[i].At.Before(events[j].At)
		}
		return events[i].Exact && !events[j].Exact
	})
	wet := false
	var open wetSpan
	for _, e := range events {
		switch {
		case e.Wet && !wet:
			open = wetSpan{Start: e.At, Exact: e.Exact}
			wet = true
		case !e.Wet && wet:
			open.End = e.At
			t.Spans = append(t.Spans, open)
			wet = false
		}
	}
	if wet {
		open.End = t.Latest
		t.Spans = append(t.Spans, open)
	}
	for _, r := range reports {
		if r.HourlyHundredths <= 0 {
			continue
		}
		if _, ok := t.firstOverlap(r.At.Add(-rainHour), r.At); !ok {
			t.Spans = append(t.Spans, wetSpan{Start: r.At.Add(-rainHour), End: r.At})
		}
	}
	sort.Slice(t.Spans, func(i, j int) bool { return t.Spans[i].Start.Before(t.Spans[j].Start) })
	return t
}

// firstOverlap returns the first wet stretch that touches [from, to]. A stretch seen at a
// single report counts for one minute.
func (t stationTruth) firstOverlap(from, to time.Time) (wetSpan, bool) {
	for _, s := range t.Spans {
		end := s.End
		if !end.After(s.Start) {
			end = s.Start.Add(time.Minute)
		}
		if s.Start.Before(to) && end.After(from) {
			return s, true
		}
	}
	return wetSpan{}, false
}

// share returns n over of, rounded to three places, nil when of is zero.
func share(n, of int) *float64 {
	if of == 0 {
		return nil
	}
	v := math.Round(float64(n)/float64(of)*1000) / 1000
	return &v
}

// startError summarizes the start time errors.
func startError(errs []float64) StartError {
	if len(errs) == 0 {
		return StartError{}
	}
	sorted := append([]float64(nil), errs...)
	sort.Float64s(sorted)
	mid := len(sorted) / 2
	median := sorted[mid]
	if len(sorted)%2 == 0 {
		median = (sorted[mid-1] + sorted[mid]) / 2
	}
	var sum float64
	for _, e := range errs {
		sum += math.Abs(e)
	}
	return StartError{
		Count:          len(errs),
		MedianMinutes:  math.Round(median*10) / 10,
		MeanAbsMinutes: math.Round(sum/float64(len(errs))*10) / 10,
	}
}
