package skua

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/google/go-cmp/cmp"
)

// TestFileStoreDisk checks that a second store, standing in for a fresh
// launch, reuses a value a first one saved, and misses when the file is stale,
// broken, missing, or from a clock that moved back.
func TestFileStoreDisk(t *testing.T) {
	t.Parallel()
	tests := []struct {
		WantResult string
		WantOK     bool
		NoDir      bool
		Corrupt    bool
		Shift      time.Duration
	}{{ // Test 0: A fresh start within the TTL reuses the saved value.
		WantResult: "saved", WantOK: true, Shift: 5 * time.Hour,
	}, { // Test 1: A fresh start past the TTL misses.
		Shift: 7 * time.Hour,
	}, { // Test 2: A broken file misses.
		Corrupt: true,
	}, { // Test 3: With no folder, nothing outlives the process.
		NoDir: true,
	}, { // Test 4: A clock moved back past the file's write misses.
		Shift: -7 * time.Hour,
	}}
	for testNum, test := range tests {
		t.Run(fmt.Sprintf("test %d", testNum), func(t *testing.T) {
			t.Parallel()
			dir := t.TempDir()
			if test.NoDir {
				dir = ""
			}
			now := time.Date(2026, 12, 7, 9, 0, 0, 0, time.UTC)
			first := newFileStore[string](dir, "test_", 6*time.Hour, func() time.Time { return now })
			first.put("k", "saved")
			if test.Corrupt {
				if err := os.WriteFile(first.path("k"), []byte("{"), 0o600); err != nil {
					t.Fatalf("write: %v", err)
				}
			}
			second := newFileStore[string](dir, "test_", 6*time.Hour, func() time.Time { return now.Add(test.Shift) })
			got, ok := second.get("k")
			if diff := cmp.Diff(test.WantOK, ok); diff != "" {
				t.Errorf("ok mismatch (-want +got):\n%s", diff)
			}
			if diff := cmp.Diff(test.WantResult, got); diff != "" {
				t.Errorf("value mismatch (-want +got):\n%s", diff)
			}
		})
	}
}

// TestFileStorePrune checks a save clears this store's files gone stale and
// leaves fresh ones and other stores' files alone.
func TestFileStorePrune(t *testing.T) {
	t.Parallel()
	dir := t.TempDir()
	now := time.Now()
	old := now.Add(-7 * time.Hour)
	for _, name := range []string{"wildlife_1.00_1.00_2026-12-01.json", "season_1.00_1.00_3.json"} {
		p := filepath.Join(dir, name)
		if err := os.WriteFile(p, []byte("{}"), 0o600); err != nil {
			t.Fatalf("write: %v", err)
		}
		if err := os.Chtimes(p, old, old); err != nil {
			t.Fatalf("chtimes: %v", err)
		}
	}
	if err := os.WriteFile(filepath.Join(dir, "wildlife_2.00_2.00_2026-12-07.json"), []byte("{}"), 0o600); err != nil {
		t.Fatalf("write: %v", err)
	}
	s := newFileStore[int](dir, wildlifeFilePrefix, 6*time.Hour, func() time.Time { return now })
	s.put("3.00_3.00", 1)
	entries, err := os.ReadDir(dir)
	if err != nil {
		t.Fatalf("read dir: %v", err)
	}
	var got []string
	for _, e := range entries {
		got = append(got, e.Name())
	}
	want := []string{"season_1.00_1.00_3.json", "wildlife_2.00_2.00_2026-12-07.json", "wildlife_3.00_3.00.json"}
	if diff := cmp.Diff(want, got); diff != "" {
		t.Errorf("files mismatch (-want +got):\n%s", diff)
	}
}
