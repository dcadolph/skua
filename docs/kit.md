# Skua kit

The `skua` command line prints Skua's weather data as JSON, so any program can use the same feeds
the app does. It needs no keys. Build it with `go build ./cmd/skua`.

## Commands

| Command&nbsp;  | Place                | Returns                                              |
|----------------|----------------------|------------------------------------------------------|
| `forecast`     | `--lat` and `--lon`  | Current conditions, hourly points, and daily points  |
| `alerts`       | `--lat` and `--lon`  | Active National Weather Service alerts               |
| `air`          | `--lat` and `--lon`  | Current air quality                                  |
| `marine`       | `--lat` and `--lon`  | Coastal sea state                                    |
| `tides`        | `--lat` and `--lon`  | Coastal high and low water                           |
| `lightning`    | `--lat` and `--lon`  | Near-term storm and strike risk                      |
| `aurora`       | `--lat` and `--lon`  | Planetary Kp and aurora visibility                   |
| `radar`        | None                 | Current radar frames                                 |
| `rainscore`    | None                 | How the Mac app's logged rain calls fared            |

Add `--pretty` for indented JSON.

`rainscore` reads the rain log the Mac app writes (see the README) and scores the calls of the
last seven days, or `--days N`, against the nearest airport's reports. `--log` reads another
copy of the log. A rain call that came true is a hit, one that did not is a false alarm, a dry
call before rain is a miss, and the rest are correct dry calls. `caught` is the share of calls
with rain ahead that called it, and `trusted` is the share of rain calls that came true. A call
waits as `pending` until a later report covers its hour. Start errors are in minutes, positive
when the rain came late, and count only rain whose start time the reports give to the minute.

## Output

JSON goes to stdout, compact and followed by one newline. Each command prints the same shape the
Go package and the app use: `forecast` prints a `skua.Forecast`, `alerts` a `skua.Alerts`, and
so on. Field names and units are in the Go doc comments. Temperatures are Celsius, wind is
kilometers per hour, precipitation is millimeters, and times are UTC in RFC 3339.

## Errors and exit codes

| Code | Meaning                                                                 |
|------|-------------------------------------------------------------------------|
| 0    | Success. stdout holds the JSON.                                         |
| 1    | A feed failed or returned bad data. stderr holds one line saying which. |
| 2    | A bad command, flag, or place. stderr holds one line saying what.       |

Nothing is printed to stdout on a failure, so a caller can treat any stdout as valid JSON.

## Example

```sh
skua forecast --lat 30.27 --lon -97.74 --pretty
```
