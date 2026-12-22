package skua

import (
	"context"
	"errors"
	"sync/atomic"
	"testing"
	"time"
)

// TestCachingWildlifeProvider checks hits, expiry, separate days, and uncached errors.
func TestCachingWildlifeProvider(t *testing.T) {
	t.Parallel()
	var calls atomic.Int32
	fail := false
	next := WildlifeProviderFunc(func(_ context.Context, _ Location, _ time.Time) (Wildlife, error) {
		calls.Add(1)
		if fail {
			return Wildlife{}, ErrProvider
		}
		return Wildlife{RadiusKm: WildlifeRadiusKm}, nil
	})
	now := time.Date(2026, 12, 7, 9, 0, 0, 0, time.UTC)
	c := NewCachingWildlifeProvider(next, WithWildlifeClock(func() time.Time { return now }))
	loc := Location{Lat: 30.271, Lon: -97.741}
	ctx := context.Background()
	_, _ = c.Wildlife(ctx, loc, now)
	_, _ = c.Wildlife(ctx, Location{Lat: 30.272, Lon: -97.742}, now)
	if got := calls.Load(); got != 1 {
		t.Errorf("calls after a nearby repeat = %d, want 1", got)
	}
	_, _ = c.Wildlife(ctx, loc, now.AddDate(0, 0, 1))
	if got := calls.Load(); got != 2 {
		t.Errorf("calls after a new day = %d, want 2", got)
	}
	now = now.Add(5 * time.Hour)
	_, _ = c.Wildlife(ctx, loc, time.Date(2026, 12, 7, 0, 0, 0, 0, time.UTC))
	if got := calls.Load(); got != 2 {
		t.Errorf("calls within six hours = %d, want 2", got)
	}
	now = now.Add(2 * time.Hour)
	_, _ = c.Wildlife(ctx, loc, time.Date(2026, 12, 7, 0, 0, 0, 0, time.UTC))
	if got := calls.Load(); got != 3 {
		t.Errorf("calls after expiry = %d, want 3", got)
	}
	fail = true
	if _, err := c.Wildlife(ctx, Location{Lat: 1, Lon: 1}, now); !errors.Is(err, ErrProvider) {
		t.Errorf("err = %v, want ErrProvider", err)
	}
	if _, err := c.Wildlife(ctx, Location{Lat: 1, Lon: 1}, now); !errors.Is(err, ErrProvider) {
		t.Errorf("second err = %v, want ErrProvider, since errors are not cached", err)
	}
}

// TestNewCachingWildlifeProviderPanics checks a nil provider is refused.
func TestNewCachingWildlifeProviderPanics(t *testing.T) {
	t.Parallel()
	defer func() {
		if recover() == nil {
			t.Error("no panic on a nil provider")
		}
	}()
	NewCachingWildlifeProvider(nil)
}
