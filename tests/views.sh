#!/bin/bash
# Check on Linux that the code of the interface fits together: names, types and concurrency.
# SwiftUI and AppKit exist only on macOS, so tests/linux/swiftui has stand-ins for what the app
# uses of them. If the app uses something new, it has to be added there. How the app looks is
# seen in the pictures that tests/screens.sh makes on a Mac.
# Usage: tests/views.sh [--built]   (--built: "swift build --build-tests" has already been run)
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${1:-}" = --built ] || swift build --package-path App
MODULES=App/.build/debug/Modules OUT=App/.build/views FAILED=0
mkdir -p "$OUT"
compile() { swiftc -swift-version 6 -I "$OUT" -I "$MODULES" -module-cache-path "$OUT/cache" -parse-as-library "$@"; }

for m in UniformTypeIdentifiers AppKit SwiftUI; do
  compile -suppress-warnings -emit-module -module-name "$m" -o "$OUT/$m.swiftmodule" "tests/linux/swiftui/$m.swift"
done
check() { # check <module> <arguments...>: a warning counts like an error
  local m=$1; shift
  if compile -warnings-as-errors -module-name "$m" "$@"; then echo "  ok   $m"; else echo "  FAIL $m"; FAILED=1; fi
}
check BaoEFIViews -emit-module -o "$OUT/BaoEFIViews.swiftmodule" App/Sources/BaoEFIViews/*.swift
check BaoEFI -typecheck App/Sources/BaoEFI/*.swift
check BaoEFIScreens -typecheck App/Sources/BaoEFIScreens/Screens.swift   # not WindowPicture.swift: only macOS can compile it
[ "$FAILED" = 0 ] && echo "ALL VIEWS FIT TOGETHER"
exit "$FAILED"
