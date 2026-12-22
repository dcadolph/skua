package skua

import (
	"context"
	"fmt"
	"time"
)

// Wildlife cache settings.
const (
	// wildlifeTTL is how long cached reports stay fresh. A week or a month of
	// reports changes slowly, and the API asks for restraint.
	wildlifeTTL = 6 * time.Hour
	// wildlifeFilePrefix starts the name of every reports file kept on disk.
	wildlifeFilePrefix = "wildlife_"
)

// CachingWildlifeProvider wraps a WildlifeProvider and serves recent reports
// from memory, and from disk when given a folder.
type CachingWildlifeProvider struct {
	// next is the wrapped provider consulted on a cache miss.
	next WildlifeProvider
	// ttl is how long cached reports stay fresh.
	ttl time.Duration
	// dir is the folder reports are kept in across launches, empty for memory only.
	dir string
	// now returns the current time and is overridable in tests.
	now func() time.Time
	// store holds cached reports by place and day.
	store *fileStore[Wildlife]
}

// CachingWildlifeOption configures a CachingWildlifeProvider.
type CachingWildlifeOption func(*CachingWildlifeProvider)

// NewCachingWildlifeProvider wraps next with a reports cache held in memory.
func NewCachingWildlifeProvider(next WildlifeProvider, opts ...CachingWildlifeOption) *CachingWildlifeProvider {
	if next == nil {
		panic("NewCachingWildlifeProvider: next WildlifeProvider required")
	}
	c := &CachingWildlifeProvider{next: next, ttl: wildlifeTTL, now: time.Now}
	for _, opt := range opts {
		opt(c)
	}
	c.store = newFileStore[Wildlife](c.dir, wildlifeFilePrefix, c.ttl, c.now)
	return c
}

// WithWildlifeTTL sets how long cached reports stay fresh.
func WithWildlifeTTL(d time.Duration) CachingWildlifeOption {
	return func(c *CachingWildlifeProvider) { c.ttl = d }
}

// WithWildlifeClock sets the clock, mainly for tests.
func WithWildlifeClock(now func() time.Time) CachingWildlifeOption {
	return func(c *CachingWildlifeProvider) { c.now = now }
}

// WithWildlifeDir keeps reports in dir as well as in memory, so a fresh start
// within the TTL reuses them instead of asking again. An empty dir keeps them
// in memory only.
func WithWildlifeDir(dir string) CachingWildlifeOption {
	return func(c *CachingWildlifeProvider) { c.dir = dir }
}

// Wildlife returns cached reports for the place and day when fresh, otherwise
// fetches and caches them. Places within about a kilometer share an entry.
// Errors are never cached.
func (c *CachingWildlifeProvider) Wildlife(ctx context.Context, loc Location, day time.Time) (Wildlife, error) {
	key := fmt.Sprintf("%.2f_%.2f_%s", loc.Lat, loc.Lon, day.Format(time.DateOnly))
	if w, ok := c.store.get(key); ok {
		return w, nil
	}
	w, err := c.next.Wildlife(ctx, loc, day)
	if err != nil {
		return Wildlife{}, err
	}
	c.store.put(key, w)
	return w, nil
}
