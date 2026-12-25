![Skua](assets/skua-banner.png)

# skua

A free weather app for iPhone and Mac with a bird who keeps a field notebook. No ads, no paid
tier, and no server: everything runs on the device.

## Bonxie

Bonxie is the bird. She is a great skua and a retired field ornithologist who spent forty summers
at a North Atlantic seabird colony keeping the station's weather log, and she never stopped. She
leads with the number that matters, notices what changed, and talks about birds when the weather
actually matters to them. On dull days she keeps it to one line. During a warning she drops
everything but the instructions.

Who she is and how she talks is written down in [docs/bonxie.md](docs/bonxie.md). Her lines ship
inside the app, so the voice works offline and sends nothing anywhere.

One other voice sits beside her: Plain, which is just the forecast.

## Architecture

The iPhone and Mac apps are SwiftUI with widgets, and they share their cards, stores, and
providers. The Mac app is its own desktop app, not the phone app in a window: a sidebar of
places, a dashboard laid out for a wide window, full-window radar, a menu bar item, and desktop
widgets. Places, plans, layouts, and settings sync between the two through iCloud key-value
storage. The weather providers, the line banks, and the caches are
a Go package bound into the app as a framework with gomobile, so there is no backend to run.
The forecast comes from Apple WeatherKit on the device, with Open-Meteo through the Go core as the
fallback. Every source sits behind a single-method provider interface, so adding or swapping one
does not touch the rest.

## Data sources

| Domain                      | Source                                                   |
| --------------------------- | -------------------------------------------------------- |
| Forecast, minute rain, moon | Apple WeatherKit on the device, Open-Meteo as a fallback |
| Air quality                 | Open-Meteo air quality                                   |
| Marine and waves            | Open-Meteo marine                                        |
| Lightning potential         | Open-Meteo                                               |
| Aurora                      | NOAA Space Weather Prediction Center                     |
| Radar and satellite         | RainViewer                                               |
| Severe alerts               | National Weather Service, api.weather.gov                |
| Tides                       | NOAA Tides and Currents                                  |
| On this day                 | Wikipedia                                                |
| Recent months, for Bonxie   | Open-Meteo past days                                     |

## Features

- Bonxie's daily entry: a line and a short briefing grounded in the numbers on screen, with a
  weather read on your next calendar event.
- A notebook that remembers: the last three months of weather at each place, so Bonxie can say
  "first real rain in 14 days" or "pressure down 9 millibars since yesterday" when it is true.
- Since yesterday: when today's high, rain chance, or rain arrival moved since yesterday's
  forecast, a card shows what changed and Bonxie mentions the biggest move.
- Dated corrections: when the forecast moves during the day, Bonxie adds a stamped note, e.g.
  "1:15 PM correction: rain now due about 3 hours earlier than the 7:10 AM forecast."
- Minute rain: when rain starts and stops where you stand.
- Severe alerts: official warnings in plain language.
- Cards you arrange: air quality, marine, aurora, tides, lightning, UV, wind, comfort,
  radar, and more, with presets and color themes.
- Plans: tell Skua about a run, ride, hike, or trip and it reads the weather for that window.
- Flight plan: the day and the week ahead at a glance.

## Kit

The `skua` command line prints the same feeds as JSON for other programs, with no server and no
keys. `go build ./cmd/skua`, then run e.g. `skua forecast --lat 30.27 --lon -97.74`. The commands,
output, and exit codes are in [docs/kit.md](docs/kit.md).

## Building

```sh
go test ./...
ios/core.sh build
cd ios && SKUA_DEV_TEAM=<team id> xcodegen generate
```

Then open `ios/Skua.xcodeproj` in Xcode. The `Skua` scheme builds the iPhone app and `SkuaMac`
builds the Mac app. `ios/core.sh build` runs `gomobile bind` and stamps the framework with the commit
it came from. The framework and the generated project are not tracked in git. `gobind` is recorded as a tool in `go.mod`, so `go mod tidy` keeps it.

`ios/SkuaShots/shoot.sh [folder]` makes the App Store iPhone and Apple Watch screenshots on
simulators with no clicks. It installs the apps with a recorded Miami day and a sample calendar,
runs the `SkuaShots` UI test, opens each watch page, and writes the PNGs to the folder. It also
draws the widget screens and frames the store set listed in `ios/SkuaShots/store.txt` into
`store/`, each shot under its headline at 1320 by 2868.

### Rain log

`ios/RainLog/install.sh` starts a launch agent that runs the installed Mac app with
`-SkuaRainLog` every ten minutes. Each run records Skua's call for the next hour, the minute
forecast behind it, and the nearest airport's weather reports, then exits without a window. The
log is in the app's App Group container. `skua rainscore` scores the calls against the rain the
airport reported. `install.sh remove` stops the agent and keeps the log. An airport can sit a
few miles from the place, so a passing shower can fall on one and miss the other.

## Status

A work in progress, running on the owner's phone and Mac. Interfaces change freely.

## The name

A skua is a stout seabird that rides storm fronts and makes its living robbing other birds in
mid-air. Bonxie is what Shetlanders call the great skua.

## License

Apache 2.0. See [LICENSE](LICENSE).
