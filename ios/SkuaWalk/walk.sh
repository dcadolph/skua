#!/bin/sh
# walk.sh goes through Skua's first launch on a simulator with the app erased,
# saying yes to everything, no to everything, or with a phone that cannot be
# found, and saves a picture of each step.
#
# Usage: walk.sh yes|no|lost|sheet simulator-id output-folder derived-data-folder
# Build first with: xcodebuild build-for-testing -scheme SkuaWalk
set -eu

case $1 in
yes) walk=testEveryYes ;;
no) walk=testEveryNo ;;
lost) walk=testLost ;;
sheet) walk=testLostUnderSheet ;;
*)
	echo "Usage: walk.sh yes|no|lost|sheet simulator-id output-folder derived-data-folder" >&2
	exit 1
	;;
esac
udid=$2 out=$3 derived=$4
mkdir -p "$out"
cd "$(dirname "$0")/.."
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl uninstall "$udid" com.dcadolph.Skua 2>/dev/null || true
xcrun simctl privacy "$udid" reset all com.dcadolph.Skua 2>/dev/null || true
if [ "$1" = lost ] || [ "$1" = sheet ]; then
	xcrun simctl location "$udid" clear
else
	xcrun simctl location "$udid" set 44.05,-123.09
fi
TEST_RUNNER_SKUA_WALK_DIR="$out" xcodebuild test-without-building -scheme SkuaWalk \
	-destination "id=$udid" -derivedDataPath "$derived" \
	-only-testing:"SkuaWalk/WalkTests/$walk" -quiet
