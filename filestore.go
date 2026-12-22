package skua

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

// fileStore keeps values with an expiry in memory and, given a folder, on disk,
// so a fresh start within the TTL reuses them instead of asking again.
type fileStore[T any] struct {
	// dir is the folder values are kept in across launches, empty for memory only.
	dir string
	// prefix starts the name of every file this store writes.
	prefix string
	// ttl is how long a stored value stays fresh.
	ttl time.Duration
	// now returns the current time and is overridable in tests.
	now func() time.Time
	// mu guards entries.
	mu sync.Mutex
	// entries holds the values read or written by this process, by key.
	entries map[string]fileEntry[T]
}

// fileEntry is a stored value with its expiry, in memory and on disk.
type fileEntry[T any] struct {
	// Value is the stored value.
	Value T `json:"value"`
	// Expires is when the entry stops being fresh.
	Expires time.Time `json:"expires"`
}

// newFileStore builds a store whose files start with prefix.
func newFileStore[T any](dir, prefix string, ttl time.Duration, now func() time.Time) *fileStore[T] {
	return &fileStore[T]{dir: dir, prefix: prefix, ttl: ttl, now: now, entries: make(map[string]fileEntry[T])}
}

// get returns the fresh value for key from memory, or from disk on a first
// look, and reports whether there was one.
func (s *fileStore[T]) get(key string) (T, bool) {
	now := s.now()
	s.mu.Lock()
	entry, ok := s.entries[key]
	s.mu.Unlock()
	if !ok {
		if entry, ok = s.load(key, now); ok {
			s.mu.Lock()
			s.entries[key] = entry
			s.mu.Unlock()
		}
	}
	if !ok || !now.Before(entry.Expires) {
		var zero T
		return zero, false
	}
	return entry.Value, true
}

// put stores v under key for a TTL from now.
func (s *fileStore[T]) put(key string, v T) {
	entry := fileEntry[T]{Value: v, Expires: s.now().Add(s.ttl)}
	s.mu.Lock()
	s.entries[key] = entry
	s.mu.Unlock()
	s.save(key, entry)
}

// path is the file the entry for key is kept in.
func (s *fileStore[T]) path(key string) string {
	return filepath.Join(s.dir, s.prefix+key+".json")
}

// load reads the entry for key from disk. A missing, unreadable, or stale
// file is a miss, as is one that claims to run past a full TTL from now,
// which means the clock moved back since it was written.
func (s *fileStore[T]) load(key string, now time.Time) (fileEntry[T], bool) {
	if s.dir == "" {
		return fileEntry[T]{}, false
	}
	data, err := os.ReadFile(s.path(key))
	if err != nil {
		return fileEntry[T]{}, false
	}
	var entry fileEntry[T]
	if err := json.Unmarshal(data, &entry); err != nil {
		return fileEntry[T]{}, false
	}
	if !now.Before(entry.Expires) || entry.Expires.After(now.Add(s.ttl)) {
		return fileEntry[T]{}, false
	}
	return entry, true
}

// save writes the entry for key to disk whole, through a temporary file, and
// clears out files gone stale. The memory copy serves the process either way,
// so a failed write only costs the next fresh start a fetch.
func (s *fileStore[T]) save(key string, entry fileEntry[T]) {
	if s.dir == "" {
		return
	}
	data, err := json.Marshal(entry)
	if err != nil {
		return
	}
	if err := os.MkdirAll(s.dir, 0o700); err != nil {
		return
	}
	tmp, err := os.CreateTemp(s.dir, s.prefix+"*.tmp")
	if err != nil {
		return
	}
	_, werr := tmp.Write(data)
	cerr := tmp.Close()
	if werr != nil || cerr != nil || os.Rename(tmp.Name(), s.path(key)) != nil {
		_ = os.Remove(tmp.Name())
		return
	}
	s.prune(key)
}

// prune removes this store's files last written more than a TTL ago, other
// than the one for key, so old places and days do not pile up.
func (s *fileStore[T]) prune(key string) {
	names, err := os.ReadDir(s.dir)
	if err != nil {
		return
	}
	cutoff := s.now().Add(-s.ttl)
	keep := filepath.Base(s.path(key))
	for _, e := range names {
		name := e.Name()
		if name == keep || !strings.HasPrefix(name, s.prefix) {
			continue
		}
		if info, err := e.Info(); err == nil && info.ModTime().Before(cutoff) {
			_ = os.Remove(filepath.Join(s.dir, name))
		}
	}
}
