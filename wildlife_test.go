package skua

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
	"github.com/google/go-cmp/cmp/cmpopts"
)

// The fixtures in testdata were recorded from the live iNaturalist API on
// 2026-12-08 for the three public sample places, trimmed to the fields Skua
// reads, with photographer names replaced.

// testPlaces are the public sample places the fixtures were recorded at.
var testPlaces = map[string]Location{ //nolint:gochecknoglobals // Not modified, simplifies testing.
	"tokyo":   {Lat: 35.68, Lon: 139.69},
	"seattle": {Lat: 47.61, Lon: -122.33},
	"london":  {Lat: 51.51, Lon: -0.13},
}

// testFixture reads a file from testdata.
func testFixture(t *testing.T, name string) []byte {
	t.Helper()
	b, err := os.ReadFile(filepath.Join("testdata", name))
	if err != nil {
		t.Fatalf("read fixture: %v", err)
	}
	return b
}

// testINatServer serves a place's recorded responses and logs each request
// path with its query.
type testINatServer struct {
	// mu guards Requests.
	mu sync.Mutex
	// Requests are the paths and queries asked, in order.
	Requests []string
}

// newTestINatServer starts a server for place. Taxa other than the recorded
// raccoon dog are not found.
func newTestINatServer(t *testing.T, place string) (*httptest.Server, *testINatServer) {
	t.Helper()
	birds := testFixture(t, "inat_birds_"+place+".json")
	others := testFixture(t, "inat_other_"+place+".json")
	hist := testFixture(t, "inat_histogram_seattle_butterflies.json")
	taxon := testFixture(t, "inat_taxon_855310.json")
	log := &testINatServer{}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		log.mu.Lock()
		log.Requests = append(log.Requests, r.URL.Path+"?"+r.URL.RawQuery)
		log.mu.Unlock()
		switch {
		case r.URL.Path == "/observations/species_counts" && r.URL.Query().Get("taxon_id") == "3":
			_, _ = w.Write(birds)
		case r.URL.Path == "/observations/species_counts":
			_, _ = w.Write(others)
		case r.URL.Path == "/observations/histogram":
			_, _ = w.Write(hist)
		case r.URL.Path == "/taxa/855310":
			_, _ = w.Write(taxon)
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(srv.Close)
	return srv, log
}

// TestINaturalistWildlife checks the grouped list, the request count, and
// the months asked for only where they decide a note, for each sample place.
func TestINaturalistWildlife(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Place         string
		WantGroups    map[string]int
		WantSeasons   []string
		WantRequests  int
		WantScientist int
	}{{ // Test 0: Tokyo has every group, and enough of each with a trait to skip months.
		Place: "tokyo",
		WantGroups: map[string]int{"birds": 12, "mammals": 8, "reptiles": 8, "amphibians": 2,
			"butterflies": 23, "dragonflies": 7},
		WantSeasons: []string{}, WantRequests: 2, WantScientist: 4,
	}, { // Test 1: Seattle asks months for its lone butterfly and dragonfly, not its two snakes.
		Place: "seattle",
		WantGroups: map[string]int{"birds": 12, "mammals": 21, "reptiles": 2, "amphibians": 9,
			"butterflies": 1, "dragonflies": 1},
		WantSeasons: []string{"butterflies", "dragonflies"}, WantRequests: 4,
	}, { // Test 2: London asks months for its lone lizard and dragonfly.
		Place: "london",
		WantGroups: map[string]int{"birds": 12, "mammals": 12, "reptiles": 1, "amphibians": 6,
			"butterflies": 3, "dragonflies": 1},
		WantSeasons: []string{"reptiles", "dragonflies"}, WantRequests: 4,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			srv, log := newTestINatServer(t, test.Place)
			day := time.Date(2026, 12, 8, 0, 0, 0, 0, time.UTC)
			got, err := NewINaturalist(WithINaturalistBaseURL(srv.URL)).Wildlife(
				context.Background(), testPlaces[test.Place], day)
			if err != nil {
				t.Fatalf("Wildlife: %v", err)
			}
			groups := map[string]int{}
			keys := []string{}
			seasons := []string{}
			scientific := 0
			for _, g := range got.Groups {
				groups[g.Key] = len(g.Species)
				keys = append(keys, g.Key)
				if len(g.Months) > 0 {
					seasons = append(seasons, g.Key)
					if g.InSeason {
						t.Errorf("%s in season in December", g.Key)
					}
				}
				for _, s := range g.Species {
					if s.Group != g.Key || s.Name == "" || s.Scientific == "" {
						t.Errorf("species %+v is malformed in %s", s, g.Key)
					}
					if s.Common == "" {
						scientific++
						if s.Name != s.Scientific {
							t.Errorf("species %d named %q, want its scientific name", s.TaxonID, s.Name)
						}
					}
					if (s.PhotoURL == "") != (s.PhotoLicense == "") || (s.PhotoURL == "") != (s.PhotoCredit == "") {
						t.Errorf("species %d has a partial photo", s.TaxonID)
					}
				}
			}
			if diff := cmp.Diff(test.WantGroups, groups); diff != "" {
				t.Errorf("groups mismatch (-want +got):\n%s", diff)
			}
			if diff := cmp.Diff([]string{"birds", "mammals", "reptiles", "amphibians", "butterflies",
				"dragonflies"}, keys); diff != "" {
				t.Errorf("group order mismatch (-want +got):\n%s", diff)
			}
			if diff := cmp.Diff(test.WantSeasons, seasons); diff != "" {
				t.Errorf("months mismatch (-want +got):\n%s", diff)
			}
			if diff := cmp.Diff(test.WantScientist, scientific); diff != "" {
				t.Errorf("scientific-name rows mismatch (-want +got):\n%s", diff)
			}
			counts := 0
			for _, r := range log.Requests {
				if strings.HasPrefix(r, "/observations/") {
					counts++
				}
			}
			if diff := cmp.Diff(test.WantRequests, counts); diff != "" {
				t.Errorf("list requests mismatch (-want +got):\n%s", diff)
			}
			if got.Today == nil || dangerous(got.Today.Species) || got.Today.Species.Common == "" {
				t.Errorf("creature of the day %+v", got.Today)
			}
		})
	}
}

// TestINaturalistQueries checks each call asks for research grade reports in
// the right window, radius, and taxa.
func TestINaturalistQueries(t *testing.T) {
	t.Parallel()
	srv, log := newTestINatServer(t, "seattle")
	day := time.Date(2026, 12, 8, 0, 0, 0, 0, time.UTC)
	if _, err := NewINaturalist(WithINaturalistBaseURL(srv.URL)).Wildlife(
		context.Background(), testPlaces["seattle"], day); err != nil {
		t.Fatalf("Wildlife: %v", err)
	}
	tests := []struct {
		Prefix    string
		WantParts []string
	}{{ // Test 0: Birds over the past week.
		Prefix:    "/observations/species_counts?",
		WantParts: []string{"taxon_id=3", "d1=2026-12-01", "quality_grade=research", "radius=25", "lat=47.6100"},
	}, { // Test 1: The rest over the past month, in one call, without pets, livestock, and bats.
		Prefix: "/observations/species_counts?",
		WantParts: []string{"taxon_id=40151%2C26036%2C20978%2C47224%2C47792", "d1=2026-11-08",
			"without_taxon_id=118552%2C47144%2C74113%2C209233%2C121578%2C123070%2C324492%2C40268",
			"quality_grade=research"},
	}, { // Test 2: Months by month of year.
		Prefix:    "/observations/histogram?",
		WantParts: []string{"interval=month_of_year", "taxon_id=47224", "quality_grade=research"},
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			for _, r := range log.Requests {
				if !strings.HasPrefix(r, test.Prefix) {
					continue
				}
				found := true
				for _, part := range test.WantParts {
					found = found && strings.Contains(r, part)
				}
				if found {
					return
				}
			}
			t.Errorf("no request with %v among %v", test.WantParts, log.Requests)
		})
	}
}

// TestINaturalistFeatured checks the creature of the day takes a promo-safe
// photo when its taxon has one, and the cleaned fact with its source.
func TestINaturalistFeatured(t *testing.T) {
	t.Parallel()
	srv, _ := newTestINatServer(t, "tokyo")
	loc := testPlaces["tokyo"]
	n := NewINaturalist(WithINaturalistBaseURL(srv.URL))
	day := time.Date(2026, 12, 8, 0, 0, 0, 0, time.UTC)
	w, err := n.Wildlife(context.Background(), loc, day)
	if err != nil {
		t.Fatalf("Wildlife: %v", err)
	}
	for d := 0; d < 365; d++ {
		if s, _ := FeaturedSpecies(w, loc, day); s.TaxonID == 855310 {
			break
		}
		day = day.AddDate(0, 0, 1)
	}
	got, err := n.Wildlife(context.Background(), loc, day)
	if err != nil {
		t.Fatalf("Wildlife: %v", err)
	}
	if got.Today == nil || got.Today.Species.TaxonID != 855310 {
		t.Fatalf("creature of the day %+v, want the raccoon dog", got.Today)
	}
	want := Featured{
		Species: Species{
			TaxonID: 855310, Name: "Japanese Raccoon Dog", Common: "Japanese Raccoon Dog",
			Scientific: "Nyctereutes viverrinus", Group: "mammals", Count: 74,
			PhotoURL:     "https://inaturalist-open-data.s3.amazonaws.com/photos/172952085/medium.jpeg",
			PhotoCredit:  "(c) a photographer, some rights reserved (CC BY), uploaded by a photographer",
			PhotoLicense: "cc-by",
			URL:          "https://www.inaturalist.org/taxa/855310",
		},
		Fact:    "The Japanese raccoon dog, also known as tanuki in Japanese, is a subspecies of the Asian raccoon dog.",
		FactURL: "https://en.wikipedia.org/wiki/Japanese_raccoon_dog",
	}
	if diff := cmp.Diff(want, *got.Today, cmpopts.IgnoreFields(Species{}, "AncestorIDs")); diff != "" {
		t.Errorf("featured mismatch (-want +got):\n%s", diff)
	}
}

// TestINaturalistErrors checks a failed list call is an error and a failed
// fact or months call only leaves them out.
func TestINaturalistErrors(t *testing.T) {
	t.Parallel()
	tests := []struct {
		FailPath     string
		Want         error
		WantFact     bool
		WantSeasoned bool
	}{{ // Test 0: The bird list fails.
		FailPath: "taxon_id=3", Want: ErrProvider,
	}, { // Test 1: The other list fails.
		FailPath: "without_taxon_id", Want: ErrProvider,
	}, { // Test 2: The months fail, and the groups stay without them.
		FailPath: "/observations/histogram", WantFact: false, WantSeasoned: false,
	}, { // Test 3: Nothing fails.
		FailPath: "nothing", WantSeasoned: true,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			birds := testFixture(t, "inat_birds_seattle.json")
			others := testFixture(t, "inat_other_seattle.json")
			hist := testFixture(t, "inat_histogram_seattle_butterflies.json")
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if strings.Contains(r.URL.Path+"?"+r.URL.RawQuery, test.FailPath) {
					w.WriteHeader(http.StatusServiceUnavailable)
					return
				}
				switch {
				case r.URL.Path == "/observations/histogram":
					_, _ = w.Write(hist)
				case r.URL.Query().Get("taxon_id") == "3":
					_, _ = w.Write(birds)
				case r.URL.Path == "/observations/species_counts":
					_, _ = w.Write(others)
				default:
					http.NotFound(w, r)
				}
			}))
			defer srv.Close()
			got, err := NewINaturalist(WithINaturalistBaseURL(srv.URL)).Wildlife(
				context.Background(), testPlaces["seattle"], time.Date(2026, 12, 8, 0, 0, 0, 0, time.UTC))
			if !errors.Is(err, test.Want) {
				t.Fatalf("err = %v, want %v", err, test.Want)
			}
			if test.Want != nil {
				return
			}
			if got.Today == nil || (got.Today.Fact != "") != test.WantFact {
				t.Errorf("creature of the day %+v", got.Today)
			}
			seasoned := false
			for _, g := range got.Groups {
				seasoned = seasoned || len(g.Months) > 0
			}
			if seasoned != test.WantSeasoned {
				t.Errorf("months present = %v, want %v", seasoned, test.WantSeasoned)
			}
		})
	}
}

// TestINaturalistSeasonCache checks months are kept across a fresh start and
// asked again once a month has passed.
func TestINaturalistSeasonCache(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Shift        time.Duration
		WantRequests int
	}{{ // Test 0: A week later the months come from disk.
		Shift: 7 * 24 * time.Hour, WantRequests: 0,
	}, { // Test 1: Past a month they are asked again.
		Shift: 31 * 24 * time.Hour, WantRequests: 1,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			srv, log := newTestINatServer(t, "seattle")
			dir := t.TempDir()
			now := time.Date(2026, 12, 8, 9, 0, 0, 0, time.UTC)
			loc := testPlaces["seattle"]
			first := NewINaturalist(WithINaturalistBaseURL(srv.URL), WithINaturalistSeasonDir(dir),
				WithINaturalistClock(func() time.Time { return now }))
			if _, err := first.season(context.Background(), loc, 47224); err != nil {
				t.Fatalf("season: %v", err)
			}
			second := NewINaturalist(WithINaturalistBaseURL(srv.URL), WithINaturalistSeasonDir(dir),
				WithINaturalistClock(func() time.Time { return now.Add(test.Shift) }))
			months, err := second.season(context.Background(), loc, 47224)
			if err != nil {
				t.Fatalf("season: %v", err)
			}
			if diff := cmp.Diff([]int{4, 9, 78, 416, 664, 1099, 1246, 1288, 390, 69, 6, 2}, months); diff != "" {
				t.Errorf("months mismatch (-want +got):\n%s", diff)
			}
			if diff := cmp.Diff(1+test.WantRequests, len(log.Requests)); diff != "" {
				t.Errorf("requests mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestInSeason checks the half an average month bar and the small sample floor.
func TestInSeason(t *testing.T) {
	t.Parallel()
	butterflies := []int{4, 9, 78, 416, 664, 1099, 1246, 1288, 390, 69, 6, 2}
	tests := []struct {
		Months     []int
		Month      time.Month
		WantResult bool
	}{
		{Months: butterflies, Month: time.December, WantResult: false},         // Test 0: Winter.
		{Months: butterflies, Month: time.April, WantResult: true},             // Test 1: Below average, above half.
		{Months: butterflies, Month: time.March, WantResult: false},            // Test 2: Too early.
		{Months: butterflies, Month: time.September, WantResult: true},         // Test 3: Late summer.
		{Months: []int{0, 0, 0, 0, 0, 20, 0, 0, 0, 0, 0, 0}, Month: time.June}, // Test 4: Too few reports.
		{Months: nil, Month: time.June, WantResult: false},                     // Test 5: Unknown.
		{Months: []int{5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5}, Month: time.January, // Test 6: Even all year.
			WantResult: true},
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantResult, inSeason(test.Months, test.Month)); diff != "" {
				t.Errorf("mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestLicensed checks the allowed and promo license sets.
func TestLicensed(t *testing.T) {
	t.Parallel()
	tests := []struct {
		Code      string
		WantApp   bool
		WantPromo bool
	}{
		{Code: "cc0", WantApp: true, WantPromo: true},          // Test 0: Public domain dedication.
		{Code: "cc-by", WantApp: true, WantPromo: true},        // Test 1: Attribution only.
		{Code: "CC-BY", WantApp: true, WantPromo: true},        // Test 2: Upper case.
		{Code: "cc-by-sa", WantApp: true, WantPromo: false},    // Test 3: Share-alike stays out of promo.
		{Code: "cc-by-nc-nd", WantApp: true, WantPromo: false}, // Test 4: Non-commercial stays out of promo.
		{Code: "", WantApp: false, WantPromo: false},           // Test 5: All rights reserved.
		{Code: "cc-by-xx", WantApp: false, WantPromo: false},   // Test 6: Unknown.
	}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if got := licensed(test.Code, AllowedPhotoLicenses); got != test.WantApp {
				t.Errorf("app = %v, want %v", got, test.WantApp)
			}
			if got := licensed(test.Code, PromoPhotoLicenses); got != test.WantPromo {
				t.Errorf("promo = %v, want %v", got, test.WantPromo)
			}
		})
	}
}

// TestFeaturedSpecies checks the pick prefers photos, never picks a dangerous
// animal, holds for a day and a place, draws from more than birds, and handles
// an empty list.
func TestFeaturedSpecies(t *testing.T) {
	t.Parallel()
	loc := Location{Lat: 30.3, Lon: -97.7}
	day := time.Date(2026, 12, 7, 0, 0, 0, 0, time.UTC)
	birds := WildlifeGroup{Key: "birds"}
	for i := 0; i < 15; i++ {
		s := Species{TaxonID: i + 1, Common: fmt.Sprintf("Bird %d", i), Group: "birds"}
		if i%2 == 0 {
			s.PhotoURL = "photo"
		}
		birds.Species = append(birds.Species, s)
	}
	mammals := WildlifeGroup{Key: "mammals", Species: []Species{
		{TaxonID: 100, Common: "Black Bear", PhotoURL: "photo", AncestorIDs: []int{41636}},
		{TaxonID: 101, Common: "Red Fox", PhotoURL: "photo", AncestorIDs: []int{42054}},
	}}
	w := Wildlife{Groups: []WildlifeGroup{birds, mammals}}
	picks := map[int]bool{}
	for d := 0; d < 60; d++ {
		s, ok := FeaturedSpecies(w, loc, day.AddDate(0, 0, d))
		if !ok || s.PhotoURL == "" || s.TaxonID == 100 {
			t.Fatalf("day %d pick %+v, ok %v", d, s, ok)
		}
		picks[s.TaxonID] = true
	}
	if !picks[101] || len(picks) < 5 {
		t.Errorf("picks over sixty days %v: want the fox and several birds", picks)
	}
	got, _ := FeaturedSpecies(w, loc, day)
	again, _ := FeaturedSpecies(w, loc, day.Add(20*time.Hour))
	if again.TaxonID != got.TaxonID {
		t.Errorf("pick changed within the day: %d then %d", got.TaxonID, again.TaxonID)
	}
	noPhotos := Wildlife{Groups: []WildlifeGroup{{Key: "birds", Species: []Species{{TaxonID: 1, Common: "A"}}}}}
	if s, ok := FeaturedSpecies(noPhotos, loc, day); !ok || s.TaxonID != 1 {
		t.Errorf("no-photo pick %+v, ok %v: want one anyway", s, ok)
	}
	onlyBear := Wildlife{Groups: []WildlifeGroup{mammals}}
	onlyBear.Groups[0].Species = onlyBear.Groups[0].Species[:1]
	if s, ok := FeaturedSpecies(onlyBear, loc, day); ok {
		t.Errorf("picked %+v from a list holding only a bear", s)
	}
	if _, ok := FeaturedSpecies(Wildlife{}, loc, day); ok {
		t.Error("empty list picked a species")
	}
}

// TestWikipediaURL checks article links are cleaned and anything else dropped.
func TestWikipediaURL(t *testing.T) {
	t.Parallel()
	tests := []struct {
		WantResult string
		In         string
	}{{ // Test 0: Plain HTTP with a raw space.
		In: "http://en.wikipedia.org/wiki/Northern shoveler", WantResult: "https://en.wikipedia.org/wiki/Northern_shoveler",
	}, { // Test 1: Already clean.
		In: "https://en.wikipedia.org/wiki/Mallard", WantResult: "https://en.wikipedia.org/wiki/Mallard",
	}, { // Test 2: Empty.
		In: "", WantResult: "",
	}, { // Test 3: Not Wikipedia.
		In: "https://example.com/wiki/Mallard", WantResult: "",
	}, { // Test 4: A look-alike host.
		In: "https://notwikipedia.org/wiki/Mallard", WantResult: "",
	}, { // Test 5: Not a web link.
		In: "javascript:alert(1)", WantResult: "",
	}, { // Test 6: Surrounding space.
		In: "  https://wikipedia.org/wiki/Mallard ", WantResult: "https://wikipedia.org/wiki/Mallard",
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantResult, wikipediaURL(test.In)); diff != "" {
				t.Errorf("url mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestFactText checks the cleanup and the length limit.
func TestFactText(t *testing.T) {
	t.Parallel()
	long := strings.Repeat("word ", 100) + "end."
	tests := []struct {
		In         string
		WantResult string
	}{{ // Test 0: Tags, nested parentheticals, and entities go.
		In:         "The <b>robin</b> (<i>Turdus</i> (a thrush)) is a bird &amp; a singer.",
		WantResult: "The robin is a bird & a singer.",
	}, { // Test 1: Whole sentences are kept within the limit.
		In:         "One. X" + strings.Repeat("x", 330) + ". Three.",
		WantResult: "One.",
	}, { // Test 2: One overlong sentence is cut at a word.
		In:         long,
		WantResult: strings.TrimSpace(strings.Repeat("word ", 64)) + "...",
	}, { // Test 3: Empty stays empty.
		In: "", WantResult: "",
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			if diff := cmp.Diff(test.WantResult, factText(test.In)); diff != "" {
				t.Errorf("fact mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestFeaturedFactFallback checks a creature of the day with no fact gives way
// to the next in turn that has one, and that the day's pick stays when none of
// the first few do. Only the recorded raccoon dog has a fact on the server.
func TestFeaturedFactFallback(t *testing.T) {
	t.Parallel()
	srv, _ := newTestINatServer(t, "tokyo")
	loc := testPlaces["tokyo"]
	n := NewINaturalist(WithINaturalistBaseURL(srv.URL))
	start := time.Date(2026, 12, 8, 0, 0, 0, 0, time.UTC)
	w, err := n.Wildlife(context.Background(), loc, start)
	if err != nil {
		t.Fatalf("Wildlife: %v", err)
	}
	// position is where the raccoon dog falls in a day's turn, or -1.
	position := func(day time.Time) int {
		for i, s := range featuredCandidates(w, loc, day) {
			if s.TaxonID == 855310 {
				return i
			}
		}
		return -1
	}
	tests := []struct {
		Name     string
		Want     func(int) bool
		WantFact bool
	}{{ // Test 0: the raccoon dog second or third in turn is shown, with its fact.
		Name: "falls back", Want: func(p int) bool { return p >= 1 && p < featuredFactTries }, WantFact: true,
	}, { // Test 1: the raccoon dog past the tries leaves the day's pick, with no fact.
		Name: "keeps the pick", Want: func(p int) bool { return p >= featuredFactTries }, WantFact: false,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			day := start
			for d := 0; d < 365 && !test.Want(position(day)); d++ {
				day = day.AddDate(0, 0, 1)
			}
			if !test.Want(position(day)) {
				t.Fatalf("%s: no day in a year puts the raccoon dog where the test needs it", test.Name)
			}
			got, err := n.Wildlife(context.Background(), loc, day)
			if err != nil {
				t.Fatalf("Wildlife: %v", err)
			}
			if got.Today == nil {
				t.Fatalf("%s: no creature of the day", test.Name)
			}
			first := featuredCandidates(got, loc, day)[0]
			if test.WantFact {
				if got.Today.Species.TaxonID != 855310 || got.Today.Fact == "" {
					t.Errorf("%s: got taxon %d with fact %q, want the raccoon dog with its fact",
						test.Name, got.Today.Species.TaxonID, got.Today.Fact)
				}
				return
			}
			if got.Today.Species.TaxonID != first.TaxonID || got.Today.Fact != "" {
				t.Errorf("%s: got taxon %d with fact %q, want the day's pick %d with none",
					test.Name, got.Today.Species.TaxonID, got.Today.Fact, first.TaxonID)
			}
		})
	}
}
