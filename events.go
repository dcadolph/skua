package skua

import (
	"slices"
	"strings"
	"time"
	"unicode"
)

// outdoorPlanKinds are the kinds of the user's own plans that happen outdoors.
var outdoorPlanKinds = []string{"run", "ride", "hike", "camp", "swim"} //nolint:gochecknoglobals // Fixed table.

// outdoorWords are the whole words in an event title that mark it outdoors.
// English only.
var outdoorWords = []string{ //nolint:gochecknoglobals // Fixed table.
	"hike", "hikes", "hiking", "beach", "park", "picnic", "run", "running", "jog", "jogging",
	"ride", "riding", "bike", "biking", "cycle", "cycling", "walk", "walking", "stroll", "ramble",
	"swim", "swimming", "camp", "camping", "garden", "gardening", "trail", "trails", "birding",
	"birdwatching", "fishing", "kayak", "kayaking", "canoe", "canoeing", "paddle", "paddling",
	"climb", "climbing", "golf", "zoo", "nature", "outdoor", "outdoors", "playground", "lake",
	"river", "woods", "forest", "orchard", "safari", "barbecue", "bbq", "allotment", "backpacking",
}

// CalendarEvent is an event on the user's calendar or one of their own plans.
type CalendarEvent struct {
	// Title is the event's title.
	Title string
	// PlanKind is the kind of the user's own plan, like hike, empty for a
	// calendar event.
	PlanKind string
	// Start is when the event begins.
	Start time.Time
	// End is when the event ends. An end not after the start reads as an hour.
	End time.Time
	// Location is where the event is when the calendar knows its coordinates,
	// nil otherwise. Skua never geocodes an address.
	Location *Location
}

// OutdoorEvent reports whether an event happens outdoors: one of the user's
// own plans of an outdoor kind, or a title holding an outdoor word whole, so
// "Park" counts and "Parking permit" does not.
func OutdoorEvent(title, planKind string) bool {
	if slices.Contains(outdoorPlanKinds, strings.ToLower(planKind)) {
		return true
	}
	words := strings.FieldsFunc(strings.ToLower(title), func(r rune) bool { return !unicode.IsLetter(r) })
	return slices.ContainsFunc(words, func(w string) bool { return slices.Contains(outdoorWords, w) })
}

// EventNotes returns the notes about wildlife whose windows overlap an outdoor
// event at the shown place, and none for an indoor event or one whose known
// coordinates fall outside the reports' radius. Notes about the weather alone
// are left out, since the event's own grade covers the weather.
func EventNotes(e CalendarEvent, place Location, notes []FieldNote) []FieldNote {
	out := []FieldNote{}
	if !OutdoorEvent(e.Title, e.PlanKind) {
		return out
	}
	if e.Location != nil && haversineKM(place.Lat, place.Lon, e.Location.Lat, e.Location.Lon) > WildlifeRadiusKm {
		return out
	}
	end := e.End
	if !end.After(e.Start) {
		end = e.Start.Add(time.Hour)
	}
	for _, n := range notes {
		if n.Group != "" && n.Start.Before(end) && e.Start.Before(n.End) {
			out = append(out, n)
		}
	}
	return out
}
