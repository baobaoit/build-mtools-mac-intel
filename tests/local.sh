#!/bin/bash
# Fast tests for scripts/efi-safe that run on Linux: macOS commands are replaced
# by stand-ins and the "partition" is a plain file. Needs mtools and dosfstools.
# The real thing is tested on macOS by tests/e2e.sh.
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
# shellcheck source=tests/standins.sh
. "$ROOT/tests/standins.sh"
make_standins "$W"
DEVICE="$W/dev/rdisk9s1"
export PATH="$W/bin:$PATH" EFI_SAFE_YES=1

FAILED=0
ok() { if [ "$1" = "$2" ]; then echo "  ok   $3"; else echo "  FAIL $3: expected '$2', got '$1'"; FAILED=1; fi; }
same() { if cmp -s "$1" "$2"; then echo same; else echo different; fi; }
# A fresh device, pulled and edited.
setup() {
  rm -rf "$W/w" "$W/faults" "$W/sudo-calls" "$W/sudo-output" "$W/osa-calls" "$W/unreadable" "$DEVICE"
  truncate -s 8M "$DEVICE"; mkfs.fat "$DEVICE" >/dev/null
  mmd -i "$DEVICE" ::/EFI; cp "$DEVICE" "$W/before"
  (cd "$W" && ./efi-safe pull disk9s1 w) > "$W/out" 2>&1 || cat "$W/out"
  echo change > "$W/file"; mcopy -i "$W/w/work.img" "$W/file" ::/EFI/file
  rm -f "$W/w/efi-safe.log"
}
run() { (cd "$W" && ./efi-safe "$@") > "$W/out" 2>&1; echo $?; }
stages() { sed -n 's/^@ //p' "$W/w/efi-safe.log" 2>/dev/null | paste -sd, -; }

# Without arguments, run every file of tests/local at the same time.
if [ $# = 0 ]; then
  rm -rf "$W"; pids=()
  out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
  for t in "$ROOT"/tests/local/*.sh; do "$0" "$t" > "$out/$(basename "$t")" 2>&1 & pids+=($!); done
  for p in "${pids[@]}"; do wait "$p" || FAILED=1; done
  cat "$out"/*
  [ "$FAILED" = 0 ] && echo "ALL LOCAL TESTS PASSED"
else
  basename "$1" .sh
  # shellcheck source=/dev/null
  . "$1"
fi
exit "$FAILED"
