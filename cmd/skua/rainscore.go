package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"

	"github.com/dcadolph/skua"
)

// rainLogFunc opens the rain log at a path.
type rainLogFunc func(path string) (io.ReadCloser, error)

// defaultRainLog is where the Mac app writes its rain log, under the home folder.
const defaultRainLog = "Library/Group Containers/group.com.dcadolph.skuaweather/RainLog/calls.jsonl"

// rainScore scores the Mac app's rain calls over the last days and writes the score as JSON.
func rainScore(args []string, stdout, stderr io.Writer, f feeds) int {
	fs := flag.NewFlagSet("skua rainscore", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	path := fs.String("log", "", "")
	days := fs.Int("days", 7, "")
	pretty := fs.Bool("pretty", false, "")
	if err := fs.Parse(args); err != nil {
		return fail(stderr, codeUsage, fmt.Errorf("%w: %w", ErrUsage, err))
	}
	if fs.NArg() > 0 {
		return fail(stderr, codeUsage, fmt.Errorf("%w: unexpected argument %q", ErrUsage, fs.Arg(0)))
	}
	if *days < 1 {
		return fail(stderr, codeUsage, fmt.Errorf("%w: --days must be 1 or more", ErrUsage))
	}
	if *path == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return fail(stderr, codeUsage, fmt.Errorf("%w: home folder: %w", ErrUsage, err))
		}
		*path = filepath.Join(home, defaultRainLog)
	}
	rc, err := f.rainLog(*path)
	if err != nil {
		return fail(stderr, codeFeed, fmt.Errorf("%w: rain log: %w", ErrFeed, err))
	}
	calls, err := skua.ReadRainCalls(rc)
	_ = rc.Close()
	if err != nil {
		return fail(stderr, codeFeed, fmt.Errorf("%w: rain log: %w", ErrFeed, err))
	}
	to := f.now().UTC()
	score := skua.ScoreRain(calls, to.AddDate(0, 0, -*days), to)
	out, err := json.Marshal(score)
	if err != nil {
		return fail(stderr, codeFeed, fmt.Errorf("%w: encode: %w", ErrFeed, err))
	}
	return write(stdout, stderr, string(out), *pretty)
}

// openRainLog opens the rain log file.
func openRainLog(path string) (io.ReadCloser, error) {
	return os.Open(path)
}
