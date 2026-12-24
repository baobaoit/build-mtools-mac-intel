# shellcheck shell=bash
# make_standins <dir>: puts a copy of efi-safe and stand-ins for macOS commands
# into <dir>, so that it runs on Linux with <dir>/dev/rdisk9s1 as the partition.
# Used by tests/local.sh and by the tests of the app.
fake() { printf '#!/bin/bash\n%s\n' "$2" > "$W/bin/$1"; chmod +x "$W/bin/$1"; }
make_standins() {
  local root; root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
  W=$1; mkdir -p "$W/bin" "$W/dev" "$W/run"
sed -e 's#/usr/libexec/PlistBuddy#PlistBuddy#; s#/sbin/fsck_msdos#fsck_msdos#' \
    -e "s#^export PATH=\"#&$W/bin:#" \
    -e "s#/dev/r\\\$DEV#$W/dev/r\$DEV#g; s#/var/run#$W/run#" \
    "$root/scripts/efi-safe" > "$W/efi-safe"
chmod +x "$W/efi-safe"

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
# With $W/unreadable, the device cannot be read until it has been written.
fake dd "a=(); for x in \"\$@\"; do a+=(\"\${x/bs=1m/bs=1M}\"); done
case \"\$*\" in *of=$W/dev/r*)
  n=\$(cat $W/faults 2>/dev/null || echo 0)
  if [ \"\$n\" = blocked ]; then exit 1; fi
  if [ \"\$n\" -gt 0 ]; then echo \$((n - 1)) > $W/faults; /bin/dd \"\${a[@]}\" count=1 conv=notrunc; exit 1; fi
  rm -f $W/unreadable; exec /bin/dd \"\${a[@]}\" conv=notrunc ;;
*if=$W/dev/r*) [ ! -e $W/unreadable ] || exit 1 ;;
esac
exec /bin/dd \"\${a[@]}\""
}
[ "${BASH_SOURCE[0]}" != "$0" ] || make_standins "$1"
