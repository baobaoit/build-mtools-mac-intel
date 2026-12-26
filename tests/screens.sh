#!/bin/bash
# Draw every screen of the app on a Mac, in Light and Dark Mode, with made-up data.
# Usage: tests/screens.sh <new folder for the pictures>
set -euo pipefail
OUT=$1; mkdir "$OUT"; OUT=$(cd "$OUT" && pwd)
cd "$(dirname "$0")/.."
# shellcheck source=tests/watchdog.sh
. tests/watchdog.sh
watchdog 780   # the CI step is stopped after 15 minutes
swift build --package-path App   # with the app itself, because nothing else compiles it between releases
FAILED=0   # the pictures are printed first, because they show what is wrong
"$(swift build --package-path App --show-bin-path)/BaoEFIScreens" "$OUT" || FAILED=1

# An empty window makes a very small file.
drawn=$(find "$OUT" -name '*.png' -size +20k | wc -l | tr -d ' ')
expected=$((2 * $(grep -c 'Screen(name: "' App/Sources/BaoEFIScreens/Screens.swift)))   # Light and Dark Mode
[ "$drawn" = "$expected" ] || { echo "Expected $expected pictures, but only $drawn show something" >&2; FAILED=1; }

# Small copies in the log, for whoever can read the log but not download files.
small=$(mktemp -d)
for picture in "$OUT"/*.png; do
  name=$(basename "$picture" .png)
  sips -Z 1000 -s format jpeg -s formatOptions 50 "$picture" --out "$small/$name.jpg" >/dev/null
  echo "::group::$name"
  echo "PICTURE $name"; base64 -b 160 -i "$small/$name.jpg"; echo "END $name"
  echo "::endgroup::"
done
rm -rf "$small"
exit "$FAILED"
