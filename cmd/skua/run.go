package main

import (
	"bytes"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"sort"
	"strings"
	"time"
)

// Exit codes the command returns.
const (
	codeOK    = 0
	codeFeed  = 1
	codeUsage = 2
)

// pointFunc fetches one feed for a coordinate and returns its JSON.
type pointFunc func(lat, lon float64) (string, error)

// feeds holds the function behind each subcommand, so tests can swap in fakes.
type feeds struct {
	// forecast returns current conditions with hourly and daily points.
	forecast pointFunc
	// alerts returns the active weather alerts.
	alerts pointFunc
	// air returns current air quality.
	air pointFunc
	// marine returns coastal sea state.
	marine pointFunc
	// tides returns coastal high and low water.
	tides pointFunc
	// lightning returns near-term storm and strike risk.
	lightning pointFunc
	// aurora returns the planetary Kp and aurora visibility.
	aurora pointFunc
	// radar returns the current radar frame set, which is global.
	radar func() (string, error)
	// rainLog opens the Mac app's rain log.
	rainLog rainLogFunc
	// now returns the current time.
	now func() time.Time
}

// usage is the help text printed for help and for a usage error.
const usage = `skua prints Skua weather data as JSON.

Usage:
  skua <command> [flags]

Commands taking --lat and --lon:
  forecast   Current conditions, hourly points, and daily points.
  alerts     Active weather alerts.
  air        Current air quality.
  marine     Coastal sea state.
  tides      Coastal high and low water.
  lightning  Near-term storm and strike risk.
  aurora     Planetary Kp and aurora visibility.

Other commands:
  radar      Current radar frames. Takes no place.
  rainscore  How the Mac app's logged rain calls fared against the nearest
             airport's reports. Takes --log (the Mac app's log by default)
             and --days (7 by default).

Flags:
  --lat      Latitude in decimal degrees.
  --lon      Longitude in decimal degrees.
  --pretty   Print indented JSON.
`

// run parses args, calls the chosen feed, and writes its JSON to stdout. It returns the exit code.
func run(args []string, stdout, stderr io.Writer, f feeds) int {
	if len(args) == 0 {
		_, _ = fmt.Fprint(stderr, usage)
		return codeUsage
	}
	name, rest := args[0], args[1:]
	if name == "help" || name == "-h" || name == "--help" {
		return write(stdout, stderr, usage, false)
	}
	if name == "rainscore" {
		return rainScore(rest, stdout, stderr, f)
	}
	points := map[string]pointFunc{
		"forecast": f.forecast, "alerts": f.alerts, "air": f.air, "marine": f.marine,
		"tides": f.tides, "lightning": f.lightning, "aurora": f.aurora,
	}
	fs := flag.NewFlagSet("skua "+name, flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	lat := fs.Float64("lat", 0, "")
	lon := fs.Float64("lon", 0, "")
	pretty := fs.Bool("pretty", false, "")
	if err := fs.Parse(rest); err != nil {
		return fail(stderr, codeUsage, fmt.Errorf("%w: %w", ErrUsage, err))
	}
	if fs.NArg() > 0 {
		return fail(stderr, codeUsage, fmt.Errorf("%w: unexpected argument %q", ErrUsage, fs.Arg(0)))
	}
	set := map[string]bool{}
	fs.Visit(func(fl *flag.Flag) { set[fl.Name] = true })

	var out string
	var err error
	switch {
	case points[name] != nil:
		if !set["lat"] || !set["lon"] {
			return fail(stderr, codeUsage, fmt.Errorf("%w: %s needs --lat and --lon", ErrUsage, name))
		}
		if *lat < -90 || *lat > 90 || *lon < -180 || *lon > 180 {
			return fail(stderr, codeUsage, fmt.Errorf("%w: coordinate out of range", ErrUsage))
		}
		out, err = points[name](*lat, *lon)
	case name == "radar":
		out, err = f.radar()
	default:
		names := append([]string{"radar", "rainscore"}, keys(points)...)
		sort.Strings(names)
		return fail(stderr, codeUsage, fmt.Errorf("%w: unknown command %q, want one of %s",
			ErrUsage, name, strings.Join(names, ", ")))
	}
	if err != nil {
		return fail(stderr, codeFeed, fmt.Errorf("%w: %s: %w", ErrFeed, name, err))
	}
	return write(stdout, stderr, out, *pretty)
}

// write prints out, indented as JSON when pretty, followed by one newline.
func write(stdout, stderr io.Writer, out string, pretty bool) int {
	if pretty {
		var buf bytes.Buffer
		if err := json.Indent(&buf, []byte(out), "", "  "); err != nil {
			return fail(stderr, codeFeed, fmt.Errorf("%w: indent: %w", ErrFeed, err))
		}
		out = buf.String()
	}
	if _, err := fmt.Fprintln(stdout, strings.TrimSuffix(out, "\n")); err != nil {
		return fail(stderr, codeFeed, fmt.Errorf("%w: write: %w", ErrFeed, err))
	}
	return codeOK
}

// fail prints err to stderr and returns code.
func fail(stderr io.Writer, code int, err error) int {
	_, _ = fmt.Fprintln(stderr, "skua:", err)
	return code
}

// keys returns the names of the point feeds.
func keys(m map[string]pointFunc) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	return out
}
