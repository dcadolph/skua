package skua

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

// openMeteoHistoryDays is how many past days the history covers, about three
// months, the most Open-Meteo serves.
const openMeteoHistoryDays = 92

// HistoryDay is one day of recent weather at a place.
type HistoryDay struct {
	// Date is the start of the day in the place's time zone.
	Date time.Time `json:"date"`
	// HighC is the day's high in Celsius.
	HighC float64 `json:"highC"`
	// LowC is the day's low in Celsius.
	LowC float64 `json:"lowC"`
	// PrecipSumMM is the day's total precipitation in millimeters.
	PrecipSumMM float64 `json:"precipSumMM"`
	// DaylightSec is the length of the day from sunrise to sunset in seconds.
	DaylightSec float64 `json:"daylightSec"`
}

// HistoryHour is one hour of recent weather at a place.
type HistoryHour struct {
	// Time is the start of the hour.
	Time time.Time `json:"time"`
	// PressureHPa is the sea-level pressure in hectopascals, which equal millibars.
	PressureHPa float64 `json:"pressureHPa"`
}

// History is the recent weather record at a place, oldest first. The last day
// is today, so its values are partly forecast.
type History struct {
	// Days holds one entry per day, ending with today.
	Days []HistoryDay `json:"days"`
	// Hours holds one entry per hour across the same span.
	Hours []HistoryHour `json:"hours"`
}

// HistoryProvider returns the recent weather record for a location.
type HistoryProvider interface {
	// History fetches the record for loc.
	History(ctx context.Context, loc Location) (History, error)
}

// HistoryProviderFunc adapts an ordinary function to a HistoryProvider.
type HistoryProviderFunc func(ctx context.Context, loc Location) (History, error)

// History calls f.
func (f HistoryProviderFunc) History(ctx context.Context, loc Location) (History, error) {
	return f(ctx, loc)
}

// OpenMeteoHistory is a HistoryProvider backed by Open-Meteo's past days.
type OpenMeteoHistory struct {
	// client is the HTTP client used for requests.
	client *http.Client
	// baseURL is the forecast endpoint, overridable for testing.
	baseURL string
}

// OpenMeteoHistoryOption configures an OpenMeteoHistory provider.
type OpenMeteoHistoryOption func(*OpenMeteoHistory)

// NewOpenMeteoHistory builds an OpenMeteoHistory provider with sensible defaults.
func NewOpenMeteoHistory(opts ...OpenMeteoHistoryOption) *OpenMeteoHistory {
	o := &OpenMeteoHistory{
		client:  &http.Client{Timeout: 10 * time.Second},
		baseURL: openMeteoBaseURL,
	}
	for _, opt := range opts {
		opt(o)
	}
	return o
}

// WithHistoryHTTPClient sets the HTTP client, mainly for tests.
func WithHistoryHTTPClient(c *http.Client) OpenMeteoHistoryOption {
	return func(o *OpenMeteoHistory) { o.client = c }
}

// WithHistoryBaseURL overrides the endpoint, mainly for tests.
func WithHistoryBaseURL(u string) OpenMeteoHistoryOption {
	return func(o *OpenMeteoHistory) { o.baseURL = u }
}

// openMeteoHistoryResponse is the raw JSON returned for a history request.
type openMeteoHistoryResponse struct {
	// UTCOffsetSeconds is the place's offset from UTC, used to date each day.
	UTCOffsetSeconds int `json:"utc_offset_seconds"`
	// Hourly holds parallel arrays of hourly values.
	Hourly struct {
		// Time is the start of each hour as Unix seconds.
		Time []int64 `json:"time"`
		// Pressure is the sea-level pressure for each hour.
		Pressure []*float64 `json:"pressure_msl"`
	} `json:"hourly"`
	// Daily holds parallel arrays of daily values.
	Daily struct {
		// Time is the start of each day as Unix seconds.
		Time []int64 `json:"time"`
		// High is each day's maximum temperature.
		High []*float64 `json:"temperature_2m_max"`
		// Low is each day's minimum temperature.
		Low []*float64 `json:"temperature_2m_min"`
		// Precip is each day's precipitation total.
		Precip []*float64 `json:"precipitation_sum"`
		// Daylight is each day's daylight duration in seconds.
		Daylight []*float64 `json:"daylight_duration"`
	} `json:"daily"`
}

// History fetches the last month of daily and hourly weather for loc.
func (o *OpenMeteoHistory) History(ctx context.Context, loc Location) (History, error) {
	if err := validateLocation(loc); err != nil {
		return History{}, err
	}
	u, err := url.Parse(o.baseURL)
	if err != nil {
		return History{}, fmt.Errorf("%w: history url: %w", ErrProvider, err)
	}
	q := url.Values{}
	q.Set("latitude", strconv.FormatFloat(loc.Lat, 'f', -1, 64))
	q.Set("longitude", strconv.FormatFloat(loc.Lon, 'f', -1, 64))
	q.Set("timeformat", "unixtime")
	q.Set("timezone", "auto")
	q.Set("past_days", strconv.Itoa(openMeteoHistoryDays))
	q.Set("forecast_days", "1")
	q.Set("hourly", "pressure_msl")
	q.Set("daily", strings.Join([]string{
		"temperature_2m_max", "temperature_2m_min", "precipitation_sum", "daylight_duration",
	}, ","))
	u.RawQuery = q.Encode()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	if err != nil {
		return History{}, fmt.Errorf("%w: history request: %w", ErrProvider, err)
	}
	resp, err := o.client.Do(req)
	if err != nil {
		return History{}, fmt.Errorf("%w: history fetch: %w", ErrProvider, err)
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != http.StatusOK {
		return History{}, fmt.Errorf("%w: history status %d", ErrProvider, resp.StatusCode)
	}
	var raw openMeteoHistoryResponse
	if err := json.NewDecoder(resp.Body).Decode(&raw); err != nil {
		return History{}, fmt.Errorf("%w: history decode: %w", ErrProvider, err)
	}
	return raw.normalize(), nil
}

// normalize turns the parallel arrays into entries, skipping any day or hour
// whose values are missing.
func (r openMeteoHistoryResponse) normalize() History {
	var h History
	zone := time.FixedZone("local", r.UTCOffsetSeconds)
	d := r.Daily
	for i, ts := range d.Time {
		high, low := nullableAt(d.High, i), nullableAt(d.Low, i)
		precip, daylight := nullableAt(d.Precip, i), nullableAt(d.Daylight, i)
		if high == nil || low == nil || precip == nil {
			continue
		}
		day := HistoryDay{Date: time.Unix(ts, 0).In(zone), HighC: *high, LowC: *low, PrecipSumMM: *precip}
		if daylight != nil {
			day.DaylightSec = *daylight
		}
		h.Days = append(h.Days, day)
	}
	for i, ts := range r.Hourly.Time {
		if p := nullableAt(r.Hourly.Pressure, i); p != nil {
			h.Hours = append(h.Hours, HistoryHour{Time: time.Unix(ts, 0).In(zone), PressureHPa: *p})
		}
	}
	return h
}

// nullableAt returns the i-th value of a nullable series, or nil when it is missing.
func nullableAt(series []*float64, i int) *float64 {
	if i < 0 || i >= len(series) {
		return nil
	}
	return series[i]
}
