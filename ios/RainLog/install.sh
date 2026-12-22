#!/bin/sh
# install.sh starts the rain log: a launch agent that runs the installed Mac app with
# -SkuaRainLog every ten minutes. Each run records Skua's call for the next hour and the
# nearest airport's reports, then exits without opening a window. Score the log with
# `skua rainscore`. Run with "remove" to stop it.
set -eu

label=com.dcadolph.skua.rainlog
plist="$HOME/Library/LaunchAgents/$label.plist"
app=/Applications/Skua.app/Contents/MacOS/Skua
domain="gui/$(id -u)"

launchctl bootout "$domain/$label" 2>/dev/null || true
if [ "${1:-}" = "remove" ]; then
	rm -f "$plist"
	echo "Rain log stopped. The log itself is kept."
	exit 0
fi

[ -x "$app" ] || { echo "No Skua app at $app" >&2; exit 1; }
mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$label</string>
	<key>ProgramArguments</key>
	<array>
		<string>$app</string>
		<string>-SkuaRainLog</string>
	</array>
	<key>StartInterval</key>
	<integer>600</integer>
	<key>RunAtLoad</key>
	<true/>
	<key>ProcessType</key>
	<string>Background</string>
	<key>StandardErrorPath</key>
	<string>$HOME/Library/Logs/skua-rainlog.log</string>
</dict>
</plist>
PLIST
launchctl bootstrap "$domain" "$plist"
echo "Rain log started. It records every ten minutes."
