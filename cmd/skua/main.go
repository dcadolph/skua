// Command skua prints Skua's weather data as JSON so any program can use it. Each subcommand
// wraps one feed of the skuacore package, writes compact JSON to stdout, and writes errors to
// stderr. The contract is documented in docs/kit.md.
package main

import (
	"os"
	"time"

	"github.com/dcadolph/skua/mobile"
)

// main runs the command line with the live feeds and exits with its code.
func main() {
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr, liveFeeds()))
}

// liveFeeds returns the feeds backed by the real providers.
func liveFeeds() feeds {
	return feeds{
		forecast:  skuacore.Forecast,
		alerts:    skuacore.Alerts,
		air:       skuacore.AirQuality,
		marine:    skuacore.Marine,
		tides:     skuacore.Tides,
		lightning: skuacore.Lightning,
		aurora:    skuacore.Aurora,
		radar:     skuacore.Radar,
		rainLog:   openRainLog,
		now:       time.Now,
	}
}
