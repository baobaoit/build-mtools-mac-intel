#!/bin/bash
# Fast tests for scripts/efi-safe that run on Linux: macOS commands are replaced
# by stand-ins and the "partition" is a plain file. Needs mtools and dosfstools.
# The real thing is tested on macOS by tests/e2e.sh.
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin" "$W/dev" "$W/run"
DEVICE="$W/dev/rdisk9s1"
export PATH="$W/bin:$PATH" EFI_SAFE_YES=1

sed -e 's#/usr/libexec/PlistBuddy#PlistBuddy#; s#/sbin/fsck_msdos#fsck_msdos#' \
    -e "s#/dev/r\\\$DEV#$W/dev/r\$DEV#g; s#/var/run#$W/run#" \
    "$ROOT/scripts/efi-safe" > "$W/efi-safe"
chmod +x "$W/efi-safe"

fake() { printf '#!/bin/bash\n%s\n' "$2" > "$W/bin/$1"; chmod +x "$W/bin/$1"; }
fake uname 'echo Darwin'
fake id 'echo 501'
fake mount true
# -lint accepts everything; -convert prints the file, which the tests write as XML.
fake plutil '[ "$1" = -lint ] || cat "$5"'
fake fsck_msdos true
fake caffeinate 'shift; exec "$@"'
fake stat 'exec /usr/bin/stat -c %s "$3"'
fake diskutil '[ "$1" != list ] || printf "<key>DiskUUID</key>\n<string>U-1</string>\n"'
fake PlistBuddy 'case "$2" in
  *DeviceIdentifier*) echo disk9s1 ;; *Content*) echo EFI ;; *DiskUUID*) echo U-1 ;;
  *IOKitSize*) echo 8388608 ;; *) exit 1 ;; esac'
# sudo counts its calls and how much its command prints.
fake sudo "echo x >> $W/sudo-calls; \"\$@\" | tee -a $W/sudo-output; exit \${PIPESTATUS[0]}"
# dd: device writes fail as many times as $W/faults says, damaging the device.
fake dd "a=(); for x in \"\$@\"; do a+=(\"\${x/bs=1m/bs=1M}\"); done
case \"\$*\" in *of=$W/dev/r*)
  n=\$(cat $W/faults 2>/dev/null || echo 0)
  if [ \"\$n\" = blocked ]; then exit 1; fi
  if [ \"\$n\" -gt 0 ]; then echo \$((n - 1)) > $W/faults; /bin/dd \"\${a[@]}\" count=1 conv=notrunc; exit 1; fi
  exec /bin/dd \"\${a[@]}\" conv=notrunc ;;
*if=$W/dev/r*) [ ! -e $W/unreadable ] || exit 1 ;;
esac
exec /bin/dd \"\${a[@]}\""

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
