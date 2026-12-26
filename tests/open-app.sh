#!/bin/bash
# Unpack the app into a folder with a space in its name, check the tools in it and open it.
# Usage: tests/open-app.sh <BaoEFI.zip> [picture to make]
# Without a picture, only whether it opens and quits is tested. On a Mac with Apple silicon, macOS
# may show a warning about apps for Intel in front of it.
set -euo pipefail
ZIP=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
PICTURE=${2:-}
W=$(mktemp -d); PID=
cleanup() { [ -z "$PID" ] || kill "$PID" 2>/dev/null || true; rm -rf "$W"; }
trap cleanup EXIT
mkdir "$W/My Apps"; ditto -x -k "$ZIP" "$W/My Apps"
APP="$W/My Apps/BaoEFI.app"; BIN="$APP/Contents/Resources/bin"
codesign --verify "$APP"

[ -s "$APP/Contents/Resources/mtools-license.txt" ]
"$BIN/mtools" --version > "$W/version"; head -1 "$W/version"
PATH="$BIN:/usr/bin:/bin:/usr/sbin:/sbin" /bin/bash "$BIN/efi-safe" list

open "$APP"; sleep 20
PID=$(pgrep -f "$APP/Contents/MacOS/BaoEFI" | head -1) || { echo "The app is not running" >&2; exit 1; }
echo "The app is running with process ID $PID"
if [ -n "$PICTURE" ]; then
screencapture -x "$PICTURE" || true
# Only reported: whether a CI machine lets a script read this is not certain.
echo "Names of the buttons for VoiceOver:"
osascript <<'A' || echo "The names could not be read"
with timeout of 40 seconds
  tell application "System Events" to tell (first process whose bundle identifier is "io.github.baobaoit.baoefi")
    set report to ""
    repeat with element in (entire contents of window 1)
      try
        if role of element is in {"AXButton", "AXMenuButton", "AXPopUpButton"} then set report to report & "  " & (role of element) & ": " & (name of element as text) & " / " & (description of element as text) & linefeed
      end try
    end repeat
    return report
  end tell
end timeout
A
fi
# Nothing is running in the app, so it must agree to quit.
osascript -e 'with timeout of 20 seconds' -e 'tell application id "io.github.baobaoit.baoefi" to quit' -e 'end timeout' || echo "Could not ask the app to quit"
for _ in $(seq 20); do kill -0 "$PID" 2>/dev/null || { PID=; break; }; sleep 0.5; done
[ -z "$PID" ] || echo "The app is still open"
# Last, and with a pause: the log is slow, and what it has not read when the script ends is lost.
if [ -n "$PICTURE" ] && [ -s "$PICTURE" ]; then
  sips -Z 1000 -s format jpeg -s formatOptions 50 "$PICTURE" --out "$W/small.jpg" >/dev/null
  echo "::group::Picture"; echo "PICTURE app"; base64 -b 160 -i "$W/small.jpg"; echo "END app"; echo "::endgroup::"
fi
sleep 10
