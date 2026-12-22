package skua

import (
	"context"
	"encoding/json"
	"fmt"
	"hash/fnv"
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"
)

// Wildlife settings. Reports are real, research grade records from
// iNaturalist, never estimates, so the card can name what people actually
// reported nearby. Only species_counts is asked, never single observations,
// so no observer, map point, or obscured location ever reaches the app.
const (
	// inatBaseURL is the iNaturalist API root.
	inatBaseURL = "https://api.inaturalist.org/v1"
	// inatBirdTaxon is the iNaturalist taxon id for all birds.
	inatBirdTaxon = 3
	// inatOtherTaxa are the non-bird groups asked for in one call: mammals,
	// reptiles, amphibians, butterflies, and dragonflies with damselflies.
	inatOtherTaxa = "40151,26036,20978,47224,47792"
	// inatExcludedTaxa are left out of the non-bird call: domestic cat, dog,
	// cattle, horse, sheep, goat, and pig, and bats, which have no honest note yet.
	inatExcludedTaxa = "118552,47144,74113,209233,121578,123070,324492,40268"
	// WildlifeRadiusKm is how far from the place reports are gathered.
	WildlifeRadiusKm = 25
	// BirdDays is how many days back bird reports are gathered.
	BirdDays = 7
	// WildlifeDays is how many days back non-bird reports are gathered, longer
	// than for birds since they are reported far less often.
	WildlifeDays = 30
	// birdListMax is the most bird species kept, the most reported first.
	birdListMax = 30
	// otherListMax is the most non-bird species kept, the most reported first.
	otherListMax = 60
	// featuredPool is how many of each side's most reported species, birds and
	// the rest, the creature of the day rotates through.
	featuredPool = 10
	// featuredFactTries is how many creatures in turn are asked for a fact
	// before the day's pick is shown without one.
	featuredFactTries = 3
	// factMax is the longest the creature of the day's fact may run.
	factMax = 320
	// seasonMinReports is the fewest all-time reports a group needs here before
	// its months can say whether it is in season.
	seasonMinReports = 30
	// seasonTTL is how long a group's months of reports stay fresh. They count
	// every year on record, so they barely move in a month.
	seasonTTL = 30 * 24 * time.Hour
	// seasonFilePrefix starts the name of every months file kept on disk.
	seasonFilePrefix = "season_"
)

// Photo licenses. iNaturalist sends a lowercase code per photo, empty when all
// rights are reserved, and those photos are never kept.
const (
	// AllowedPhotoLicenses lists, comma separated, every photo license the apps
	// may show, always with the full credit and license beside the photo.
	AllowedPhotoLicenses = "cc0,pd,cc-by,cc-by-sa,cc-by-nd,cc-by-nc,cc-by-nc-sa,cc-by-nc-nd"
	// PromoPhotoLicenses lists the photo licenses promo and site use may show.
	PromoPhotoLicenses = "cc0,pd,cc-by"
)

// wildlifeGroup names one group of animals the card lists.
type wildlifeGroup struct {
	// Key is the group's stable name, like birds.
	Key string
	// Label is the group's name as shown.
	Label string
	// TaxonID is the iNaturalist taxon the group is made of.
	TaxonID int
	// Days is how many days back the group's reports reach.
	Days int
}

// wildlifeGroups are the groups in the order the card shows them, birds first.
var wildlifeGroups = []wildlifeGroup{ //nolint:gochecknoglobals // Fixed table.
	{Key: "birds", Label: "Birds", TaxonID: inatBirdTaxon, Days: BirdDays},
	{Key: "mammals", Label: "Mammals", TaxonID: 40151, Days: WildlifeDays},
	{Key: "reptiles", Label: "Reptiles", TaxonID: 26036, Days: WildlifeDays},
	{Key: "amphibians", Label: "Amphibians", TaxonID: 20978, Days: WildlifeDays},
	{Key: "butterflies", Label: "Butterflies", TaxonID: 47224, Days: WildlifeDays},
	{Key: "dragonflies", Label: "Dragonflies and damselflies", TaxonID: 47792, Days: WildlifeDays},
}

// neverFeatured are taxa that stay in the list, since a bear reported nearby
// is true and useful, but are never the creature of the day: snakes, bears,
// wild cats, wolves, crocodilians, beaded lizards, wild boar, and moose.
var neverFeatured = []int{85553, 41636, 41944, 42048, 26039, 35001, 42134, 42196} //nolint:gochecknoglobals // Fixed table.

// Wildlife is what has been reported near a place lately.
type Wildlife struct {
	// Groups hold the species reported nearby by group, birds first, with
	// empty groups left out.
	Groups []WildlifeGroup `json:"groups"`
	// Today is the creature of the day, nil when nothing was reported.
	Today *Featured `json:"today,omitempty"`
	// RadiusKm is how far from the place the reports reach.
	RadiusKm int `json:"radiusKm"`
}

// WildlifeGroup is one group's reports near a place.
type WildlifeGroup struct {
	// Key is the group's stable name: birds, mammals, reptiles, amphibians,
	// butterflies, or dragonflies.
	Key string `json:"key"`
	// Label is the group's name as shown.
	Label string `json:"label"`
	// Days is how many days back the group's reports reach.
	Days int `json:"days"`
	// Species are the group's species, the most reported first.
	Species []Species `json:"species"`
	// Months are the group's research grade reports here in every year on
	// record, January first, or empty when they were not needed.
	Months []int `json:"months,omitempty"`
	// InSeason reports whether this month is in season here by Months.
	InSeason bool `json:"inSeason"`
}

// Active reports whether the group is about now: in season here, or with three
// or more species in the current list, since report months lag behavior.
func (g WildlifeGroup) Active() bool {
	return g.InSeason || len(g.Species) >= 3
}

// Species is one species reported nearby.
type Species struct {
	// TaxonID is the iNaturalist taxon id.
	TaxonID int `json:"taxonId"`
	// Name is the name to show: the English common name, or the scientific
	// name when there is none.
	Name string `json:"name"`
	// Common is the English common name, or empty.
	Common string `json:"common"`
	// Scientific is the scientific name.
	Scientific string `json:"scientific"`
	// Group is the key of the group the species belongs to.
	Group string `json:"group"`
	// Count is how many reports were made nearby in the group's window.
	Count int `json:"count"`
	// PhotoURL is a medium photo under an allowed license, or empty.
	PhotoURL string `json:"photoUrl"`
	// PhotoCredit is the photo's full credit as the license requires, or empty.
	PhotoCredit string `json:"photoCredit"`
	// PhotoLicense is the photo's license code, like cc-by, or empty.
	PhotoLicense string `json:"photoLicense"`
	// URL is the species page on iNaturalist.
	URL string `json:"url"`
	// AncestorIDs are the taxa the species sits under, which the note engine
	// matches its trait table against.
	AncestorIDs []int `json:"ancestorIds,omitempty"`
}

// under reports whether the species is the taxon or sits under it.
func (s Species) under(taxonID int) bool {
	return s.TaxonID == taxonID || slices.Contains(s.AncestorIDs, taxonID)
}

// Featured is the creature of the day and a short fact about it.
type Featured struct {
	// Species is the featured species.
	Species Species `json:"species"`
	// Fact is the opening of its Wikipedia summary, or empty.
	Fact string `json:"fact"`
	// FactURL is the Wikipedia article the fact comes from, or empty.
	FactURL string `json:"factUrl"`
}

// WildlifeProvider reports the wildlife reported near a place before day.
type WildlifeProvider interface {
	// Wildlife returns the reports near loc for the windows ending on day.
	Wildlife(ctx context.Context, loc Location, day time.Time) (Wildlife, error)
}

// WildlifeProviderFunc adapts an ordinary function to a WildlifeProvider.
type WildlifeProviderFunc func(ctx context.Context, loc Location, day time.Time) (Wildlife, error)

// Wildlife calls f.
func (f WildlifeProviderFunc) Wildlife(ctx context.Context, loc Location, day time.Time) (Wildlife, error) {
	return f(ctx, loc, day)
}

// INaturalist is a WildlifeProvider backed by the free iNaturalist API.
type INaturalist struct {
	// client is the HTTP client used for requests.
	client *http.Client
	// baseURL is the API root, overridable for testing.
	baseURL string
	// seasonDir is the folder months of reports are kept in, empty for memory only.
	seasonDir string
	// now returns the current time and is overridable in tests.
	now func() time.Time
	// seasons caches each group's months of reports by place.
	seasons *fileStore[[]int]
}

// INaturalistOption configures an INaturalist provider.
type INaturalistOption func(*INaturalist)

// NewINaturalist builds an INaturalist provider with sensible defaults.
func NewINaturalist(opts ...INaturalistOption) *INaturalist {
	n := &INaturalist{
		client:  &http.Client{Timeout: 10 * time.Second},
		baseURL: inatBaseURL,
		now:     time.Now,
	}
	for _, opt := range opts {
		opt(n)
	}
	n.seasons = newFileStore[[]int](n.seasonDir, seasonFilePrefix, seasonTTL, n.now)
	return n
}

// WithINaturalistHTTPClient sets the HTTP client, mainly for tests.
func WithINaturalistHTTPClient(c *http.Client) INaturalistOption {
	return func(n *INaturalist) { n.client = c }
}

// WithINaturalistBaseURL overrides the API root, mainly for tests.
func WithINaturalistBaseURL(u string) INaturalistOption {
	return func(n *INaturalist) { n.baseURL = u }
}

// WithINaturalistSeasonDir keeps months of reports in dir across launches, so
// they are asked for about once a month per place and group.
func WithINaturalistSeasonDir(dir string) INaturalistOption {
	return func(n *INaturalist) { n.seasonDir = dir }
}

// WithINaturalistClock sets the clock, mainly for tests.
func WithINaturalistClock(now func() time.Time) INaturalistOption {
	return func(n *INaturalist) { n.now = now }
}

// Wildlife fetches the species reported near loc before day in two calls,
// birds over BirdDays and the other groups over WildlifeDays, asks for a
// group's months only when they decide whether a note may fire, and fetches a
// fact about the creature of the day. A missing fact or months leave them out
// rather than failing.
func (n *INaturalist) Wildlife(ctx context.Context, loc Location, day time.Time) (Wildlife, error) {
	birds, err := n.counts(ctx, loc, day, BirdDays, birdListMax, strconv.Itoa(inatBirdTaxon), "")
	if err != nil {
		return Wildlife{}, err
	}
	others, err := n.counts(ctx, loc, day, WildlifeDays, otherListMax, inatOtherTaxa, inatExcludedTaxa)
	if err != nil {
		return Wildlife{}, err
	}
	w := Wildlife{RadiusKm: WildlifeRadiusKm, Groups: groupSpecies(append(birds.species(), others.species()...))}
	for i, g := range w.Groups {
		if !needsSeason(g) {
			continue
		}
		if months, err := n.season(ctx, loc, groupTaxon(g.Key)); err == nil {
			w.Groups[i].Months = months
			w.Groups[i].InSeason = inSeason(months, day.Month())
		}
	}
	for i, s := range featuredCandidates(w, loc, day) {
		if i == featuredFactTries {
			break
		}
		f := Featured{Species: s}
		if t, err := n.taxon(ctx, s.TaxonID); err == nil {
			f.Fact = factText(t.WikipediaSummary)
			if f.Fact != "" {
				f.FactURL = wikipediaURL(t.WikipediaURL)
			}
			if p, ok := t.bestPhoto(); ok {
				f.Species.PhotoURL, f.Species.PhotoCredit, f.Species.PhotoLicense =
					p.MediumURL, p.Attribution, p.LicenseCode
			}
		}
		if w.Today == nil || f.Fact != "" {
			w.Today = &f
		}
		if f.Fact != "" {
			break
		}
	}
	return w, nil
}

// counts asks species_counts for research grade reports of taxa near loc in
// the days before day, leaving out the without taxa.
func (n *INaturalist) counts(ctx context.Context, loc Location, day time.Time, days, limit int,
	taxa, without string) (inatSpeciesCounts, error) {
	q := n.place(loc)
	q.Set("taxon_id", taxa)
	if without != "" {
		q.Set("without_taxon_id", without)
	}
	q.Set("d1", day.AddDate(0, 0, -days).Format(time.DateOnly))
	q.Set("quality_grade", "research")
	q.Set("per_page", strconv.Itoa(limit))
	q.Set("locale", "en")
	var raw inatSpeciesCounts
	if err := n.get(ctx, "/observations/species_counts?"+q.Encode(), &raw); err != nil {
		return inatSpeciesCounts{}, err
	}
	return raw, nil
}

// season returns a taxon's research grade reports near loc in every year on
// record by month, January first, from the season cache when fresh.
func (n *INaturalist) season(ctx context.Context, loc Location, taxonID int) ([]int, error) {
	key := fmt.Sprintf("%.2f_%.2f_%d", loc.Lat, loc.Lon, taxonID)
	if months, ok := n.seasons.get(key); ok {
		return months, nil
	}
	q := n.place(loc)
	q.Set("taxon_id", strconv.Itoa(taxonID))
	q.Set("quality_grade", "research")
	q.Set("interval", "month_of_year")
	q.Set("date_field", "observed")
	var raw inatHistogram
	if err := n.get(ctx, "/observations/histogram?"+q.Encode(), &raw); err != nil {
		return nil, err
	}
	months := make([]int, 12)
	for m := range months {
		months[m] = raw.Results.MonthOfYear[strconv.Itoa(m+1)]
	}
	n.seasons.put(key, months)
	return months, nil
}

// place returns the query values that center a search on loc.
func (n *INaturalist) place(loc Location) url.Values {
	q := url.Values{}
	q.Set("lat", strconv.FormatFloat(loc.Lat, 'f', 4, 64))
	q.Set("lng", strconv.FormatFloat(loc.Lon, 'f', 4, 64))
	q.Set("radius", strconv.Itoa(WildlifeRadiusKm))
	return q
}

// taxon fetches one taxon with its Wikipedia summary and photos.
func (n *INaturalist) taxon(ctx context.Context, taxonID int) (inatTaxon, error) {
	var raw inatTaxa
	if err := n.get(ctx, fmt.Sprintf("/taxa/%d?locale=en", taxonID), &raw); err != nil {
		return inatTaxon{}, err
	}
	if len(raw.Results) == 0 {
		return inatTaxon{}, fmt.Errorf("%w: taxon %d not found", ErrProvider, taxonID)
	}
	return raw.Results[0], nil
}

// wikipediaURL cleans an article link from iNaturalist, which can arrive over
// plain HTTP with raw spaces, into an HTTPS Wikipedia URL, or empty when it is
// not a Wikipedia link.
func wikipediaURL(raw string) string {
	raw = strings.ReplaceAll(strings.TrimSpace(raw), " ", "_")
	u, err := url.Parse(raw)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") {
		return ""
	}
	if host := u.Hostname(); host != "wikipedia.org" && !strings.HasSuffix(host, ".wikipedia.org") {
		return ""
	}
	u.Scheme = "https"
	return u.String()
}

// get fetches path from the API and decodes the JSON into v.
func (n *INaturalist) get(ctx context.Context, path string, v any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, n.baseURL+path, nil)
	if err != nil {
		return fmt.Errorf("%w: new request: %w", ErrProvider, err)
	}
	req.Header.Set("User-Agent", "Skua weather app")
	req.Header.Set("Accept", "application/json")
	resp, err := n.client.Do(req)
	if err != nil {
		return fmt.Errorf("%w: %w", ErrProvider, err)
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("%w: status %d", ErrProvider, resp.StatusCode)
	}
	if err := json.NewDecoder(resp.Body).Decode(v); err != nil {
		return fmt.Errorf("%w: decode: %w", ErrProvider, err)
	}
	return nil
}

// inatSpeciesCounts is the raw species_counts response.
type inatSpeciesCounts struct {
	// Results are the species with their report counts, the most reported first.
	Results []struct {
		// Count is how many reports matched.
		Count int `json:"count"`
		// Taxon is the species reported.
		Taxon inatTaxon `json:"taxon"`
	} `json:"results"`
}

// inatHistogram is the raw month of year histogram response.
type inatHistogram struct {
	// Results holds the counts.
	Results struct {
		// MonthOfYear maps the month number, "1" for January, to its reports.
		MonthOfYear map[string]int `json:"month_of_year"`
	} `json:"results"`
}

// inatTaxa is the raw taxa response.
type inatTaxa struct {
	// Results holds the requested taxon.
	Results []inatTaxon `json:"results"`
}

// inatPhoto is a photo in an iNaturalist response.
type inatPhoto struct {
	// LicenseCode is the photo's license, empty when all rights are reserved.
	LicenseCode string `json:"license_code"`
	// Attribution is the credit the license requires.
	Attribution string `json:"attribution"`
	// MediumURL is the photo at about 500 pixels.
	MediumURL string `json:"medium_url"`
}

// inatTaxon is a taxon in an iNaturalist response.
type inatTaxon struct {
	// ID is the taxon id.
	ID int `json:"id"`
	// Name is the scientific name.
	Name string `json:"name"`
	// Rank is the taxonomic rank, like species or genus.
	Rank string `json:"rank"`
	// Common is the English common name.
	Common string `json:"preferred_common_name"`
	// AncestorIDs are the taxa above this one, the root first.
	AncestorIDs []int `json:"ancestor_ids"`
	// WikipediaSummary is the opening of the Wikipedia article as HTML.
	WikipediaSummary string `json:"wikipedia_summary"`
	// WikipediaURL is the Wikipedia article's address.
	WikipediaURL string `json:"wikipedia_url"`
	// Photo is the taxon's default photo.
	Photo *inatPhoto `json:"default_photo"`
	// Photos are the taxon's curated photos, sent only for a single taxon.
	Photos []struct {
		// Photo is the curated photo.
		Photo inatPhoto `json:"photo"`
	} `json:"taxon_photos"`
}

// bestPhoto picks the taxon's photo to feature: the first one free for promo
// use, so the film can show what the app shows, else the default photo or the
// first curated one under an allowed license.
func (t inatTaxon) bestPhoto() (inatPhoto, bool) {
	all := []inatPhoto{}
	if t.Photo != nil {
		all = append(all, *t.Photo)
	}
	for _, p := range t.Photos {
		all = append(all, p.Photo)
	}
	for _, set := range []string{PromoPhotoLicenses, AllowedPhotoLicenses} {
		for _, p := range all {
			if p.MediumURL != "" && licensed(p.LicenseCode, set) {
				return p, true
			}
		}
	}
	return inatPhoto{}, false
}

// licensed reports whether a license code is in a comma separated set.
func licensed(code, set string) bool {
	return code != "" && slices.Contains(strings.Split(set, ","), strings.ToLower(code))
}

// species keeps whole species in a known group, the most reported first,
// named by the common name or else the scientific name. Photos are kept only
// under an allowed license.
func (r inatSpeciesCounts) species() []Species {
	out := []Species{}
	for _, res := range r.Results {
		t := res.Taxon
		if t.Rank != "species" {
			continue
		}
		s := Species{
			TaxonID:     t.ID,
			Name:        t.Common,
			Common:      t.Common,
			Scientific:  t.Name,
			Count:       res.Count,
			URL:         fmt.Sprintf("https://www.inaturalist.org/taxa/%d", t.ID),
			AncestorIDs: t.AncestorIDs,
		}
		if s.Name == "" {
			s.Name = t.Name
		}
		for _, g := range wildlifeGroups {
			if s.under(g.TaxonID) {
				s.Group = g.Key
				break
			}
		}
		if s.Group == "" {
			continue
		}
		if p := t.Photo; p != nil && p.MediumURL != "" && licensed(p.LicenseCode, AllowedPhotoLicenses) {
			s.PhotoURL, s.PhotoCredit, s.PhotoLicense = p.MediumURL, p.Attribution, p.LicenseCode
		}
		out = append(out, s)
	}
	return out
}

// groupSpecies sorts species into their groups in card order, keeping each
// group's order and leaving empty groups out.
func groupSpecies(species []Species) []WildlifeGroup {
	out := []WildlifeGroup{}
	for _, g := range wildlifeGroups {
		group := WildlifeGroup{Key: g.Key, Label: g.Label, Days: g.Days, Species: []Species{}}
		for _, s := range species {
			if s.Group == g.Key {
				group.Species = append(group.Species, s)
			}
		}
		if len(group.Species) > 0 {
			out = append(out, group)
		}
	}
	return out
}

// groupTaxon returns the taxon a group key is made of, or zero.
func groupTaxon(key string) int {
	for _, g := range wildlifeGroups {
		if g.Key == key {
			return g.TaxonID
		}
	}
	return 0
}

// needsSeason reports whether a group's months decide a note: it has one or
// two species, too few to count as active alone, and one of them has a trait.
// Months for any other group would change nothing, so they are never asked for.
func needsSeason(g WildlifeGroup) bool {
	if g.Active() {
		return false
	}
	for _, s := range g.Species {
		for _, tr := range traits {
			if s.under(tr.TaxonID) {
				return true
			}
		}
	}
	return false
}

// inSeason reports whether month draws at least half an average month's
// reports here. The bar sits below the average since report months lag
// behavior: frog photos peak in summer, well after the spring chorus.
func inSeason(months []int, month time.Month) bool {
	if len(months) != 12 {
		return false
	}
	total := 0
	for _, c := range months {
		total += c
	}
	return total >= seasonMinReports && months[month-1]*24 >= total
}

// FeaturedSpecies picks the creature of the day from the most reported birds
// and the most reported of the rest, each with a common name and a photo when
// any have one, the same one all day at a place and a different one most days.
// Animals that are dangerous to approach are never picked.
func FeaturedSpecies(w Wildlife, loc Location, day time.Time) (Species, bool) {
	c := featuredCandidates(w, loc, day)
	if len(c) == 0 {
		return Species{}, false
	}
	return c[0], true
}

// featuredCandidates lists the day's creature first and then the rest of its
// pool in turn, so a pick with no fact to show can give way to the next.
func featuredCandidates(w Wildlife, loc Location, day time.Time) []Species {
	var birds, rest []Species
	for _, g := range w.Groups {
		if g.Key == "birds" {
			birds = append(birds, g.Species...)
		} else {
			rest = append(rest, g.Species...)
		}
	}
	slices.SortStableFunc(rest, func(a, b Species) int { return b.Count - a.Count })
	pick := func(withPhoto bool) []Species {
		pool := []Species{}
		for _, side := range [][]Species{birds, rest} {
			n := 0
			for _, s := range side {
				if n == featuredPool {
					break
				}
				if s.Common == "" || (withPhoto && s.PhotoURL == "") || dangerous(s) {
					continue
				}
				pool = append(pool, s)
				n++
			}
		}
		return pool
	}
	pool := pick(true)
	if len(pool) == 0 {
		pool = pick(false)
	}
	if len(pool) == 0 {
		return nil
	}
	h := fnv.New32a()
	_, _ = fmt.Fprintf(h, "%s|%.1f,%.1f", day.Format(time.DateOnly), loc.Lat, loc.Lon)
	start := int(h.Sum32() % uint32(len(pool)))
	return append(pool[start:], pool[:start]...)
}

// dangerous reports whether a species is never to be the creature of the day.
func dangerous(s Species) bool {
	return slices.ContainsFunc(neverFeatured, s.under)
}

// Patterns that clean a Wikipedia summary into plain prose.
var (
	// factTagRE matches HTML tags.
	factTagRE = regexp.MustCompile(`<[^>]+>`)
	// factParenRE matches parentheticals such as pronunciations.
	factParenRE = regexp.MustCompile(`\s*\([^()]*\)`)
	// factSpaceRE matches runs of whitespace.
	factSpaceRE = regexp.MustCompile(`\s+`)
	// factSentenceRE matches the end of a sentence followed by the next one.
	factSentenceRE = regexp.MustCompile(`[.!?]\s+[A-Z]`)
)

// factText turns a Wikipedia summary into plain text: tags and parentheticals
// gone, cut to whole sentences within factMax.
func factText(summary string) string {
	s := factTagRE.ReplaceAllString(summary, "")
	for {
		next := factParenRE.ReplaceAllString(s, "")
		if next == s {
			break
		}
		s = next
	}
	s = strings.NewReplacer("&amp;", "&", "&quot;", `"`, "&#39;", "'", "&nbsp;", " ", " ,", ",").Replace(s)
	s = strings.TrimSpace(factSpaceRE.ReplaceAllString(s, " "))
	out := ""
	rest := s
	for rest != "" {
		end := len(rest)
		if loc := factSentenceRE.FindStringIndex(rest); loc != nil {
			end = loc[0] + 1
		}
		sentence := strings.TrimSpace(rest[:end])
		if out != "" && len(out)+1+len(sentence) > factMax {
			break
		}
		if out == "" && len(sentence) > factMax {
			cut := strings.LastIndex(sentence[:factMax], " ")
			if cut <= 0 {
				cut = factMax
			}
			return sentence[:cut] + "..."
		}
		out = strings.TrimSpace(out + " " + sentence)
		rest = strings.TrimSpace(rest[end:])
	}
	return out
}
