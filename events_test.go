package skua

import (
	"fmt"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
)

// TestOutdoorEvent checks plan kinds and whole-word title matches.
func TestOutdoorEvent(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Title      string
		PlanKind   string
		WantResult bool
	}{
		{Title: "Saturday hike", WantResult: true},                      // Test 0: A title word.
		{Title: "Picnic at Green Lake!", WantResult: true},              // Test 1: Punctuation and case.
		{Title: "Park", WantResult: true},                               // Test 2: The word alone.
		{Title: "Parking permit renewal", WantResult: false},            // Test 3: Not a whole word.
		{Title: "Piano lesson", WantResult: false},                      // Test 4: Indoors.
		{Title: "Thursday standup", PlanKind: "event"},                  // Test 5: An event plan with no outdoor word.
		{Title: "Thursday standup", PlanKind: "Hike", WantResult: true}, // Test 6: An outdoor plan kind.
		{Title: "Flight to Denver", PlanKind: "trip"},                   // Test 7: A trip is not outdoors.
		{Title: "Dog walk, then gardening", WantResult: true},           // Test 8: A later word.
		{Title: "", WantResult: false},                                  // Test 9: Empty.
		{Title: "Hiking-club meetup", WantResult: true},                 // Test 10: A hyphen splits words.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantResult, OutdoorEvent(test.Title, test.PlanKind)); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestEventNotes checks which wildlife notes overlap an event, and that indoor
// events, far events, and weather-only notes get none.
func TestEventNotes(t *testing.T) {
	t.Parallel()
	place := Location{Lat: 47.61, Lon: -122.33}
	day := time.Date(2026, 7, 20, 0, 0, 0, 0, time.UTC)
	at := func(h int) time.Time { return day.Add(time.Duration(h) * time.Hour) }
	notes := []FieldNote{
		{Kind: "wings", Group: "butterflies", Start: at(10), End: at(16)},
		{Kind: "dusk", Group: "mammals", Start: at(19), End: at(21)},
		{Kind: "front", Start: at(9), End: at(22)},
	}
	near := &Location{Lat: 47.70, Lon: -122.30}
	far := &Location{Lat: 45.52, Lon: -122.68}
	tests := []struct {
		Event     CalendarEvent
		WantKinds []string
	}{{ // Test 0: An afternoon walk overlaps the butterfly window, not the front.
		Event: CalendarEvent{Title: "Walk", Start: at(15), End: at(17)}, WantKinds: []string{"wings"},
	}, { // Test 1: A long hike plan overlaps both wildlife windows.
		Event:     CalendarEvent{Title: "Mt Si", PlanKind: "hike", Start: at(12), End: at(20)},
		WantKinds: []string{"wings", "dusk"},
	}, { // Test 2: An indoor event gets nothing.
		Event: CalendarEvent{Title: "Piano lesson", Start: at(15), End: at(16)}, WantKinds: []string{},
	}, { // Test 3: An event ending as a window opens does not overlap it.
		Event: CalendarEvent{Title: "Beach", Start: at(8), End: at(10)}, WantKinds: []string{},
	}, { // Test 4: An event with no end reads as an hour.
		Event: CalendarEvent{Title: "Park", Start: at(20), End: at(20)}, WantKinds: []string{"dusk"},
	}, { // Test 5: Coordinates inside the radius keep the note.
		Event: CalendarEvent{Title: "Walk", Start: at(15), End: at(17), Location: near}, WantKinds: []string{"wings"},
	}, { // Test 6: Coordinates outside the radius drop it.
		Event: CalendarEvent{Title: "Walk", Start: at(15), End: at(17), Location: far}, WantKinds: []string{},
	}, { // Test 7: An event past the forecast's hours gets nothing.
		Event: CalendarEvent{Title: "Hike", Start: at(200), End: at(204)}, WantKinds: []string{},
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantKinds, noteKinds(EventNotes(test.Event, place, notes))); diff != "" {
				t.Errorf("kinds mismatch (-want +got):\n%s", diff)
			}
		})
	}
}
