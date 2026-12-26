#!/bin/bash
# Run every test that does not need a Mac. Run this before every push: GitHub does not run them.
# Needs Linux (x86_64) with: swift 6.3, mtools, dosfstools, perl, python3, curl, unzip, file, sudo, shellcheck.
# tests/linux.sh makes private views of the system, so a container has to be started with --privileged.
# The parts that need a Mac, only on a virtual disk: tests/e2e.sh and tests/app.sh.
# Usage: tests/all.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit
for c in swift mcopy mkfs.fat perl python3 curl unzip file sudo shellcheck; do
  command -v "$c" >/dev/null || { echo "Missing: $c" >&2; exit 2; }
done
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
swift build --package-path App --build-tests > "$OUT/build" 2>&1 || { cat "$OUT/build"; echo "The app cannot be built" >&2; exit 1; }

NAMES=() PIDS=() FAILED=0
part() { # part <name> <command...>: runs next to the others
  local name=$1; shift; NAMES+=("$name")
  (start=$SECONDS code=0; "$@" > "$OUT/$name" 2>&1 </dev/null || code=$?; echo "$name: exit $code after $((SECONDS - start)) s" >> "$OUT/$name"; exit "$code") &
  PIDS+=($!)
}
part app env BAOEFI_LIVE_TESTS=1 swift test --skip-build --package-path App
part views tests/views.sh --built
part efi-safe tests/local.sh
part efi-safe-e2e sudo tests/linux.sh
part shellcheck shellcheck -x -S warning scripts/* spike/build.sh tests/*.sh
for i in "${!PIDS[@]}"; do
  wait "${PIDS[$i]}" || { FAILED=1; cat "$OUT/${NAMES[$i]}"; }
done
echo; for n in "${NAMES[@]}"; do tail -1 "$OUT/$n"; done
if [ "$FAILED" = 0 ]; then echo "ALL TESTS PASSED THAT DO NOT NEED A MAC"; else echo "SOME TESTS FAILED" >&2; fi
exit "$FAILED"
