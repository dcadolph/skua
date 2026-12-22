package skua

import (
	"context"
	"strings"
)

// VoiceLevel is the register the skua speaks in. Bonxie is the house voice and
// plain drops the personality.
type VoiceLevel string

const (
	// LevelBonxie is Bonxie, the retired field ornithologist, and the default.
	LevelBonxie VoiceLevel = "bonxie"
	// LevelPlain is the forecast with no personality.
	LevelPlain VoiceLevel = "plain"
)

// DefaultVoiceLevel is used when no level is requested or the request is unknown.
const DefaultVoiceLevel = LevelBonxie

// ParseVoiceLevel normalizes a requested level, falling back to the default for
// empty or unrecognized input.
func ParseVoiceLevel(s string) VoiceLevel {
	level := VoiceLevel(strings.ToLower(strings.TrimSpace(s)))
	switch level {
	case LevelBonxie, LevelPlain:
		return level
	default:
		return DefaultVoiceLevel
	}
}

// Voice is the personality output for a forecast.
type Voice struct {
	// Line is the short, in-character remark.
	Line string `json:"line"`
	// Briefing is the longer paragraph fusing the day into plain guidance.
	Briefing string `json:"briefing"`
	// Art names the Bonxie illustration for the weather, one of clear, night,
	// rain, fog, hot, or cold. It is empty when no picture fits, such as storms.
	Art string `json:"art,omitempty"`
}

// VoiceOpts shapes one spoken response.
type VoiceOpts struct {
	// Level is the register the skua speaks in.
	Level VoiceLevel
	// EventTitle is the next calendar event's title, empty when there is none.
	EventTitle string
	// EventWhen is the event start pre-formatted in local time, like "3 PM".
	EventWhen string
	// EventEpoch is the event start as Unix seconds, zero when there is no event.
	EventEpoch int64
	// Imperial reports whether spoken numbers use Fahrenheit and miles.
	Imperial bool
	// History is the recent weather record, empty when it could not be fetched.
	History History
	// Previous is the last forecast shown on an earlier day, nil when there is none.
	Previous *Forecast
}

// Voicer turns a forecast into the skua's voice.
type Voicer interface {
	// Speak returns the skua's take on the forecast.
	Speak(ctx context.Context, f Forecast, opts VoiceOpts) (Voice, error)
}

// VoicerFunc adapts an ordinary function to a Voicer.
type VoicerFunc func(ctx context.Context, f Forecast, opts VoiceOpts) (Voice, error)

// Speak calls fn.
func (fn VoicerFunc) Speak(ctx context.Context, f Forecast, opts VoiceOpts) (Voice, error) {
	return fn(ctx, f, opts)
}
