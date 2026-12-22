#!/bin/sh
# shoot.sh makes the App Store iPhone and Apple Watch screenshots from a
# recorded day, Miami by default. It builds the shot test and the watch app,
# installs Skua fresh with the recording in place, cleans up the status bar,
# runs the iPhone shoot, shoots the main screen in each palette, draws the
# widget screens, frames the store set listed in store.txt into store/, then
# opens each watch page and shoots it. Nothing needs a click.
#
# The replay moves every time in the recording up to now by whole minutes,
# and the shoot runs in a fixed-offset time zone that many minutes behind the
# recorded one. Every clock time on screen, sunrise, sunset, the hours, and
# the observation, then reads exactly as it did where the day was recorded.
#
# Usage: shoot.sh [output folder]
# SKUA_SHOT_PLACE names the recorded day, a folder beside this script: miami
# by default, or monterey.
# SKUA_SHOT_DEVICE names the iPhone simulator, "iPhone 17 Pro Max" by default,
# and SKUA_SHOT_WATCH the watch simulator, "Apple Watch Ultra 3 (49mm)" by
# default.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
ios=$(dirname "$here")
out=${1:-${TMPDIR:-/tmp}/skua-shots}
device=${SKUA_SHOT_DEVICE:-iPhone 17 Pro Max}
watch=${SKUA_SHOT_WATCH:-Apple Watch Ultra 3 (49mm)}
derived=${TMPDIR:-/tmp}/skua-shots-build
bundle=com.dcadolph.Skua
watchBundle=com.dcadolph.Skua.watchkitapp
place=${SKUA_SHOT_PLACE:-miami}

# Each recorded day's place: its coordinate, its name, and its offset from UTC
# in hours on the day it was recorded.
case $place in
miami) lat=25.76 lon=-80.19 name=Miami offset=-5 ;;
monterey) lat=36.60 lon=-121.89 name=Monterey offset=-8 ;;
*)
	echo "No recorded day named $place." >&2
	exit 1
	;;
esac

# simulator prints the id of the first available simulator named $1.
simulator() {
	id=$(xcrun simctl list devices available |
		grep -F "    $1 (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\) \(.*/\1/')
	if [ -z "$id" ]; then
		echo "No available simulator named $1." >&2
		exit 1
	fi
	echo "$id"
}
udid=$(simulator "$device")
wudid=$(simulator "$watch")
# Simulators left running load the Mac, so both shut down however the shoot
# ends.
trap 'xcrun simctl shutdown "$udid" 2>/dev/null; xcrun simctl shutdown "$wudid" 2>/dev/null; true' EXIT
xcrun simctl bootstatus "$udid" -b >/dev/null

cd "$ios"
xcodebuild build-for-testing -scheme SkuaShots -destination "id=$udid" \
	-derivedDataPath "$derived" -quiet
xcodebuild build -scheme SkuaWatch -destination "id=$wudid" \
	-derivedDataPath "$derived" -quiet

xcrun simctl uninstall "$udid" "$bundle" 2>/dev/null || true
xcrun simctl install "$udid" "$derived/Build/Products/Debug-iphonesimulator/Skua.app"
data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
fixture="$data/tmp/skua-fixture-$place"
mkdir -p "$fixture"
cp "$here/$place"/* "$fixture/"
# Location stays off, since a real fix would replace the shot place.
xcrun simctl privacy "$udid" revoke location "$bundle"
# Pick the replay's shift, the whole minutes since the recording, and a
# fixed-offset zone that far behind the recorded one, so every clock time on
# screen reads exactly as it was recorded. Each launch passes the same shift
# with -SkuaFixtureShift. Move each day's marker onto that zone's midnight so
# the hours still file under the right day. The replay moves only the
# forecast, so move the times in the tide, sea, air, aurora, radar, alert,
# and lightning replies by the same shift here, or the tide curve lands days
# in the past and the radar and alert times read early. Only the installed copy changes. The status bar takes a UTC time with milliseconds
# and shows it in the Mac's zone, so the shoot zone's wall clock is read as
# Mac local time and sent as UTC.
forecast="forecast-shown-$lat,$lon.json"
picked=$(python3 -I - "$here/$place/$forecast" "$fixture" "$offset" "$lat,$lon" <<'EOF'
import datetime, glob, json, math, os, sys
fc = json.load(open(sys.argv[1]))
installed = sys.argv[2]
offset = int(sys.argv[3]) * 3600
utc = datetime.timezone.utc
parse = lambda s: datetime.datetime.fromisoformat(s.replace("Z", "+00:00"))
now = datetime.datetime.now(utc)
shift = math.floor((now - parse(fc["current"]["time"])).total_seconds() / 60) * 60
# The app moves day markers by the shift's nearest whole days, so they need
# the rest here. A zone past the valid range moves a whole day, which moves
# the wall clock's date and the zone's midnights together, so the markers
# still land on them.
days = math.copysign(math.floor(abs(shift) / 86400 + 0.5), shift)
rest = shift - days * 86400
zone = offset - rest
while zone < -12 * 3600:
    zone += 86400
while zone > 14 * 3600:
    zone -= 86400
for day in fc["daily"] + ([fc["yesterday"]] if fc.get("yesterday") else []):
    moved = parse(day["date"]) + datetime.timedelta(seconds=rest)
    day["date"] = moved.strftime("%Y-%m-%dT%H:%M:%SZ")
json.dump(fc, open(os.path.join(installed, os.path.basename(sys.argv[1])), "w"))
def move(v):
    if isinstance(v, dict):
        return {k: move(x) for k, x in v.items()}
    if isinstance(v, list):
        return [move(x) for x in v]
    if isinstance(v, str) and len(v) >= 20 and "T" in v:
        try:
            t = parse(v)
            return (t + datetime.timedelta(seconds=shift)).astimezone(utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        except (ValueError, OverflowError):
            return v
    return v
for name in ("tides", "marine", "air", "aurora", "radar", "alerts", "lightning"):
    for path in glob.glob(os.path.join(installed, name + "-*.json")):
        json.dump(move(json.load(open(path))), open(path, "w"))
wall = (now + datetime.timedelta(seconds=zone)).replace(tzinfo=None).astimezone(utc)
sign = "+" if zone >= 0 else "-"
print("GMT%s%02d%02d" % (sign, abs(zone) // 3600, abs(zone) % 3600 // 60), shift,
      wall.strftime("%Y-%m-%dT%H:%M:%S.000Z"))
EOF
)
zone=${picked%% *}
rest=${picked#* }
replay=${rest%% *}
wall=${rest#* }
echo "Shooting in $zone with the replay moved $replay seconds"
# The phone test reinstalls the app, so keep the moved forecast for the watch.
cp "$fixture/$forecast" "$derived/watch-fixture.json"
xcrun simctl status_bar "$udid" override --time "$wall" \
	--dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 \
	--batteryState charged --batteryLevel 100

rm -rf "$out"
mkdir -p "$out"
status=0
TEST_RUNNER_SKUA_SHOT_DIR="$out" TEST_RUNNER_SKUA_SHOT_TZ="$zone" TEST_RUNNER_SKUA_SHOT_FIXTURE="$place" \
	TEST_RUNNER_SKUA_SHOT_SHIFT="$replay" \
	TEST_RUNNER_SKUA_SHOT_LAT="$lat" TEST_RUNNER_SKUA_SHOT_LON="$lon" TEST_RUNNER_SKUA_SHOT_NAME="$name" \
	xcodebuild test-without-building -scheme SkuaShots \
	-destination "id=$udid" -derivedDataPath "$derived" -quiet || status=$?

# The main screen once in each palette, for the site's palette strip. A
# palette given at launch stays chosen, so the default, storm, goes last for
# the widget screens after it.
data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
fixture="$data/tmp/skua-fixture-$place"
for palette in beach night forest dusk paper storm; do
	SIMCTL_CHILD_TZ="$zone" xcrun simctl launch --terminate-running-process "$udid" "$bundle" \
		-SkuaQuiet -SkuaShotFixture "$place" -SkuaFixtureReplay -SkuaFixtureShift "$replay" -SkuaShotLat "$lat" -SkuaShotLon "\"$lon\"" \
		-SkuaShotName "$name" -SkuaShotPalette "$palette" -skua.layouts.v5 default >/dev/null
	sleep 8
	xcrun simctl io "$udid" screenshot "$out/50-palette-$palette.png" >/dev/null 2>&1 || status=1
done
xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true
xcrun simctl status_bar "$udid" clear

# The widget screens for the store frames: the app draws them with the
# widget target's own views and leaves a marker once every sheet is written.
sheets="$data/tmp/widget-sheets"
if [ ! -f "$fixture/$forecast" ]; then
	echo "The recording is gone from the app after the test." >&2
	exit 1
fi
rm -rf "$sheets"
SIMCTL_CHILD_TZ="$zone" xcrun simctl launch --terminate-running-process "$udid" "$bundle" \
	-SkuaQuiet -SkuaShotFixture "$place" -SkuaFixtureReplay -SkuaFixtureShift "$replay" -SkuaShotLat "$lat" -SkuaShotLon "\"$lon\"" \
	-SkuaShotName "$name" -SkuaShotWidgets >/dev/null
tries=0
until [ -f "$sheets/done.txt" ]; do
	tries=$((tries + 1))
	if [ "$tries" -gt 60 ]; then
		echo "The widget sheets did not finish in a minute." >&2
		exit 1
	fi
	sleep 1
done
xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true
cp "$sheets"/store-*.png "$out/"
swift "$here/frame.swift" "$here/store.txt" "$out" "$out/store" || status=1

# The watch takes no status bar override, so it boots in the shoot zone for
# its own clock to agree with the app, and shuts down after.
xcrun simctl shutdown "$wudid" 2>/dev/null || true
SIMCTL_CHILD_TZ="$zone" xcrun simctl boot "$wudid"
xcrun simctl bootstatus "$wudid" -b >/dev/null
xcrun simctl uninstall "$wudid" "$watchBundle" 2>/dev/null || true
xcrun simctl install "$wudid" "$derived/Build/Products/Debug-watchsimulator/SkuaWatch.app"
wdata=$(xcrun simctl get_app_container "$wudid" "$watchBundle" data)
mkdir -p "$wdata/tmp"
cp "$derived/watch-fixture.json" "$wdata/tmp/skua-watch-fixture.json"
# Pages: 0 Now, 2 Hours, 3 Ten days. The Rain page shows only on a wet day.
for shot in 0:40-watch-now 2:41-watch-hours 3:42-watch-days; do
	SIMCTL_CHILD_TZ="$zone" xcrun simctl launch --terminate-running-process "$wudid" "$watchBundle" \
		-SkuaWatchFixture -SkuaFixtureReplay -SkuaFixtureShift "$replay" -SkuaWatchFixturePlace "$name" \
		-SkuaWatchFixtureZone "$zone" -SkuaWatchPage "${shot%%:*}" >/dev/null
	sleep 6
	xcrun simctl io "$wudid" screenshot "$out/${shot#*:}.png" >/dev/null 2>&1 || status=1
done
xcrun simctl terminate "$wudid" "$watchBundle" 2>/dev/null || true
xcrun simctl shutdown "$wudid"

ls "$out"
echo "Screenshots are in $out"
exit "$status"
