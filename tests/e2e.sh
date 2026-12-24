#!/bin/bash
# End-to-end test on a virtual disk with a real GPT EFI partition.
# Never touches a physical disk. tests/linux.sh runs some of the groups on Linux.
# On GitHub it does not run by itself any more; run it again after a change to how an EFI is read or written.
# Not "dialog" and "quit" on a Mac of your own: they add a temporary administrator and leave it there.
# Usage: tests/e2e.sh <dir containing the binaries> <core|mounted|guards|faults|dryrun|crash|clone|dialog|quit>
set -euo pipefail
export PATH="$1:$PATH" EFI_SAFE_YES=1
W=$(mktemp -d); DISK=
cleanup() { [ -z "$DISK" ] || hdiutil detach -force "$DISK" >/dev/null 2>&1 || true; rm -rf "$W"; }
trap cleanup EXIT
# shellcheck source=tests/watchdog.sh
. "$(dirname "$0")/watchdog.sh"
watchdog 1200   # every group took less than 16 minutes on a hosted Mac
fail() { echo "FAIL: $*" >&2; exit 1; }
refuses() { # refuses <expected message> <command...>
  local want=$1 out; shift
  if out=$("$@" 2>&1); then fail "should have failed: $*"; fi
  echo "$out" | grep -q "$want" || fail "expected '$want', got: $out"
}
flat() { "$@" 2>&1 | tr "\n" " "; } # one-line output, keeps the exit status (pipefail)

hdiutil create -size 4g -type SPARSE -layout NONE "$W/disk" >/dev/null
DISK=$(hdiutil attach -nomount "$W/disk.sparseimage" | awk 'NR==1{print $1}')
diskutil info "$DISK" | grep -Eq 'Virtual: +Yes|Disk Image' || fail "$DISK is not a virtual disk"
diskutil partitionDisk "$DISK" GPT JHFS+ efisafe 100% >/dev/null
EFI=$(basename "$DISK")s1
diskutil list "$DISK"
hash_dev() { sudo dd if="/dev/r$EFI" bs=1m 2>/dev/null | shasum -a 256; }

# Wrappers in EFI_SAFE_TEST_BIN are used instead of the commands of macOS, also by commands run through sudo.
fake_sudo() { # fake_sudo <directory>: count calls, keep EFI_SAFE_TEST_BIN
  printf '#!/bin/bash\necho x >> "%s"\nexec /usr/bin/sudo /usr/bin/env EFI_SAFE_TEST_BIN="$EFI_SAFE_TEST_BIN" "$@"\n' "$W/sudo-calls" > "$1/sudo"
  chmod +x "$1/sudo"
}
# shellcheck source=tests/wait-finished.sh
. "$(dirname "$0")/wait-finished.sh"

add_files() { # put a kext, a config.plist and a large file into <dir>/work.img
  head -c 3000000 /dev/urandom > "$W/payload"
  mdir -i "$1/work.img" ::/EFI >/dev/null 2>&1 || mmd -i "$1/work.img" ::/EFI
  K="$W/OC/Kexts/Test.kext/Contents"; mkdir -p "$K/MacOS"
  plutil -create xml1 "$K/Info.plist"; cp "$K/Info.plist" "$W/OC/config.plist"
  head -c 500000 /dev/urandom > "$K/MacOS/Test"
  mcopy -s -i "$1/work.img" "$W/OC" ::/EFI/
  mcopy -i "$1/work.img" "$W/payload" "::/EFI/OC/a long file name.bin"
}

case "$2" in
core)
echo "== refuses a non-EFI partition"
refuses "not an EFI partition" efi-safe pull "$(basename "$DISK")s2" "$W/no"

echo "== pull, edit, push (without cp, Finder or a mount)"
mkdir "$W/trap"
for c in cp ditto rsync open osascript mount_msdos; do
  printf '#!/bin/bash\necho "%s $*" >> "%s"\nexit 1\n' "$c" "$W/forbidden" > "$W/trap/$c"
done
fake_sudo "$W/trap"
chmod +x "$W/trap/"*
EFI_SAFE_TEST_BIN="$W/trap" efi-safe pull "$EFI" "$W/a"
before=$(hash_dev)
add_files "$W/a"
efi-safe check "$W/a"
EFI_SAFE_TEST_BIN="$W/trap" efi-safe push "$W/a"
[ ! -e "$W/forbidden" ] || fail "forbidden command used: $(cat "$W/forbidden")"
diskutil info -plist "$EFI" > "$W/info.plist"
[ -z "$(/usr/libexec/PlistBuddy -c 'Print :MountPoint' "$W/info.plist" 2>/dev/null)" ] || fail "$EFI is mounted"

echo "== macOS sees the file and the file system is clean"
sudo /sbin/fsck_msdos -n "/dev/r$EFI"
sudo diskutil mount readOnly "$EFI"
MP=$(diskutil info "$EFI" | sed -n 's/^ *Mount Point: *//p')
sudo diff -r "$W/OC/Kexts" "$MP/EFI/OC/Kexts"
sudo cmp "$W/payload" "$MP/EFI/OC/a long file name.bin"
sudo diskutil unmount "$EFI"

echo "== restore brings back the first backup"
efi-safe restore "$W/a"
[ "$(hash_dev)" = "$before" ] || fail "restore mismatch"
;;
mounted)
efi-safe pull "$EFI" "$W/a"
add_files "$W/a"
# Something else changes the EFI after the pull.
sudo dd if="$W/a/work.img" of="/dev/r$EFI" bs=1m 2>/dev/null
changed=$(hash_dev)
[ "$changed" = "$(shasum -a 256 < "$W/a/work.img")" ] || fail "the EFI was not changed"
sudo diskutil mount readOnly "$EFI"

echo "== unmounts a mounted EFI, then refuses because it changed since pull"
refuses "is mounted; unmounting.*changed since pull" flat efi-safe push "$W/a"
[ "$(hash_dev)" = "$changed" ] || fail "partition was modified"

echo "== pulls from an EFI that is mounted"
sudo diskutil mount readOnly "$EFI"
diskutil info -plist "$EFI" | grep -A1 Size
efi-safe pull "$EFI" "$W/m"
mdir -i "$W/m/work.img" ::/EFI/OC/config.plist
;;
guards)
efi-safe pull "$EFI" "$W/b"
good=$(hash_dev)
add_files "$W/b"
cp "$W/b/work.img" "$W/b/good.img"
echo "== refuses a corrupt image"
dd if=/dev/urandom of="$W/b/work.img" bs=1m count=4 conv=notrunc 2>/dev/null
refuses "check failed" efi-safe push "$W/b"
[ "$(hash_dev)" = "$good" ] || fail "partition was modified"

echo "== refuses an empty kext binary and a broken config.plist"
: > "$W/empty"; echo '<plist><dict>' > "$W/broken"
cp "$W/b/good.img" "$W/b/work.img"
mcopy -o -i "$W/b/work.img" "$W/empty" ::/EFI/OC/Kexts/Test.kext/Contents/MacOS/Test
refuses "Empty file: .*Test.kext" efi-safe push "$W/b"
cp "$W/b/good.img" "$W/b/work.img"
mcopy -o -i "$W/b/work.img" "$W/broken" ::/EFI/OC/config.plist
refuses "Invalid plist: .*config.plist" efi-safe push "$W/b"

echo "== hole 2: refuses an empty .aml file that config.plist uses, warns about others"
cp "$W/b/good.img" "$W/b/work.img"
mmd -i "$W/b/work.img" ::/EFI/OC/ACPI
mcopy -i "$W/b/work.img" "$W/empty" ::/EFI/OC/ACPI/SSDT-EC.aml
efi-safe check "$W/b" > "$W/out" 2>&1 || { cat "$W/out"; fail "an unused empty file was refused"; }
grep -q "Warning: empty, but not used by config.plist: .*SSDT-EC.aml" "$W/out" || fail "no warning"
cp "$W/OC/config.plist" "$W/declares.plist"
plutil -insert ACPI -json '{"Add":[{"Path":"SSDT-EC.aml","Enabled":true}]}' "$W/declares.plist"
mcopy -o -i "$W/b/work.img" "$W/declares.plist" ::/EFI/OC/config.plist
refuses "Empty file: .*SSDT-EC.aml" efi-safe push "$W/b"

echo "== hole 2: refuses files that differ from the source folder"
cp "$W/b/good.img" "$W/b/work.img"
efi-safe check "$W/b" "$W/OC"
head -c 1000 "$K/MacOS/Test" > "$W/cut"
mcopy -o -i "$W/b/work.img" "$W/cut" ::/EFI/OC/Kexts/Test.kext/Contents/MacOS/Test
refuses "Different from your folder: Kexts/Test.kext/Contents/MacOS/Test" efi-safe push "$W/b" "$W/OC"
cp "$W/b/good.img" "$W/b/work.img"
mdel -i "$W/b/work.img" ::/EFI/OC/Kexts/Test.kext/Contents/MacOS/Test
refuses "Missing in work.img: Kexts/Test.kext/Contents/MacOS/Test" efi-safe push "$W/b" "$W/OC"
cp "$W/b/good.img" "$W/b/work.img"
mcopy -i "$W/b/work.img" "$W/cut" ::/EFI/OC/Kexts/Test.kext/Contents/old.bin
refuses "Left over from an older version" efi-safe push "$W/b" "$W/OC"

echo "== hole 4: refuses when the Mac is low on disk space"
cp "$W/b/good.img" "$W/b/work.img"
mkdir "$W/low"
printf '#!/bin/bash\necho header\necho "disk 1000000 900000 102400 90%% /"\n' > "$W/low/df"; chmod +x "$W/low/df"
EFI_SAFE_TEST_BIN="$W/low" refuses "not enough free space" efi-safe push "$W/b"
EFI_SAFE_TEST_BIN="$W/low" refuses "not enough free space" efi-safe pull "$EFI" "$W/low-pull"
[ ! -e "$W/low-pull" ] || fail "pull left a directory behind"
[ "$(hash_dev)" = "$good" ] || fail "partition was modified"
;;
dryrun)
mkdir "$W/trap"
# A dry run must never reach sudo or unmount anything.
printf '#!/bin/bash\necho "sudo $*" >> "%s"\nexit 1\n' "$W/forbidden" > "$W/trap/sudo"
printf '#!/bin/bash\n[ "$1" != unmount ] || { echo "diskutil $*" >> "%s"; exit 1; }\nexec /usr/sbin/diskutil "$@"\n' "$W/forbidden" > "$W/trap/diskutil"
chmod +x "$W/trap/"*
dry() { EFI_SAFE_TEST_BIN="$W/trap" efi-safe "$@"; }
state() { hash_dev; (cd "$W/d" && find . -type f -exec shasum -a 256 {} + | sort); }

echo "== list and pull"
dry --dry-run list
dry pull "$EFI" "$W/d" --dry-run
[ ! -e "$W/d" ] || fail "dry run created a directory"
refuses "unknown option" efi-safe pull "$EFI" "$W/d" --dryrun
efi-safe pull "$EFI" "$W/d"
dry push -n "$W/d" | grep "would write nothing" || fail "unchanged image not reported"
add_files "$W/d"
before=$(state)

echo "== check, push and restore"
dry check -n "$W/d"
dry push --dry-run "$W/d" > "$W/out" || fail "push dry run failed"
cat "$W/out"
grep -q '+ /EFI/OC/Kexts/Test.kext/Contents/MacOS/Test' "$W/out" || fail "change not listed"
dry restore --dry-run "$W/d"
[ "$(state)" = "$before" ] || fail "a dry run changed something"
[ ! -e "$W/forbidden" ] || fail "dry run used: $(cat "$W/forbidden")"
;;
dialog|quit)
# The app asks for the password with a macOS dialog. Nobody can type here, so a
# wrapper passes the name and password of a temporary administrator instead.
PASS="t-$RANDOM$RANDOM"
sudo sysadminctl -addUser efitest -password "$PASS" -admin 2>&1 | tail -1
mkdir "$W/fake"
cat > "$W/fake/osascript" <<F
#!/bin/bash
new='user name "efitest" password "$PASS" with administrator privileges'
args=(); for a in "\$@"; do args+=("\${a/with administrator privileges/\$new}"); done
exec /usr/bin/osascript "\${args[@]}"
F
printf '#!/bin/bash\necho used >> "%s"\nexit 1\n' "$W/sudo-used" > "$W/fake/sudo"
chmod +x "$W/fake/"*
# This script plays the app: it stays open until the write is done.
gui() { EFI_SAFE_TEST_BIN="$W/fake" EFI_SAFE_DIALOG=1 EFI_SAFE_APP=$$ efi-safe "$@"; }

D="$W/My EFI's copy"
gui pull "$EFI" "$D"
before=$(hash_dev)
if [ "$2" = dialog ]; then
echo "== push through the dialog, in a folder with spaces"
add_files "$D"
gui push "$D" "$W/OC"
cat "$D/efi-safe.log"
grep -q '^@ result written$' "$D/efi-safe.log" || fail "no result in the log"
[ "$(hash_dev)" = "$(shasum -a 256 < "$D/work.img")" ] || fail "partition does not match the image"
[ ! -e "$W/sudo-used" ] || fail "sudo was used"
else
echo "== nothing is written if the app is gone when the password is typed"
true & gone=$!; wait "$gone"
EFI_SAFE_TEST_BIN="$W/fake" EFI_SAFE_DIALOG=1 EFI_SAFE_APP=$gone refuses "the app was closed" efi-safe restore "$D"
grep -q '^@ result not-written stopped$' "$D/efi-safe.log" || fail "wrong result in the log"

echo "== efi-safe is killed while restoring: the restore still completes"
sudo dd if=/dev/urandom of="/dev/r$EFI" bs=1m count=1 seek=50 2>/dev/null
[ "$(hash_dev)" != "$before" ] || fail "the partition was not changed"
rm "$D/efi-safe.log"
EFI_SAFE_TEST_BIN="$W/fake" EFI_SAFE_DIALOG=1 efi-safe restore "$D" > "$W/out" 2>&1 & job=$!
until grep -q '^@ checking$' "$D/efi-safe.log" 2>/dev/null; do sleep 0.2; done
kill -9 "$job"; pkill -9 -x osascript || true
wait_finished "$D" || fail "the write did not complete"
grep -q '^@ result restored$' "$D/efi-safe.log" || fail "the restore was cut off"
[ "$(hash_dev)" = "$before" ] || fail "restore mismatch"
fi
;;
crash)
mkdir "$W/fake"; fake_sudo "$W/fake"
echo "== hole 3: one password prompt for pull"
EFI_SAFE_TEST_BIN="$W/fake" efi-safe pull "$EFI" "$W/c"
[ "$(wc -l < "$W/sudo-calls")" -eq 1 ] || fail "pull used sudo more than once"
good=$(hash_dev)
add_files "$W/c"
# The first write to the device damages it, takes a while, and then fails.
cat > "$W/fake/dd" <<F
#!/bin/bash
case "\$*" in *of=/dev/r*)
  if [ ! -e "$W/failed" ]; then touch "$W/failed"; /bin/dd "\$@" count=2; sleep 8; exit 1; fi ;;
esac
exec /bin/dd "\$@"
F
chmod +x "$W/fake/dd"

echo "== holes 1 and 3: output closed during a failing write, one prompt"
rm "$W/sudo-calls"
(EFI_SAFE_TEST_BIN="$W/fake" efi-safe push "$W/c" || true) 2>&1 |
  until [ -e "$W/failed" ]; do sleep 0.2; done   # then the reader goes away
wait_finished "$W/c" || fail "the write did not complete"
[ -e "$W/failed" ] || fail "the fault was not injected"
grep -q "were restored" "$W/c/efi-safe.log" || fail "no rollback in the log"
[ "$(hash_dev)" = "$good" ] || fail "partition is damaged"
[ "$(wc -l < "$W/sudo-calls")" -eq 1 ] || fail "push used sudo more than once"

echo "== hole 1: terminal window closed during a failing write"
rm -f "$W/failed" "$W/c/efi-safe.log"
cat > "$W/window.py" <<'F'
import os, pty, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.execvp("efi-safe", ["efi-safe", "push", sys.argv[1]])
while not os.path.exists(sys.argv[2]):   # wait until the write has begun
    os.read(fd, 1024) if __import__("select").select([fd], [], [], 0.2)[0] else None
time.sleep(1)
os.close(fd)                             # the window is gone
F
EFI_SAFE_TEST_BIN="$W/fake" python3 "$W/window.py" "$W/c" "$W/failed"
wait_finished "$W/c" || fail "the write did not complete"
cat "$W/c/efi-safe.log"
grep -q "were restored" "$W/c/efi-safe.log" || fail "no rollback in the log"
[ "$(hash_dev)" = "$good" ] || fail "partition is damaged"

echo "== hole 1: efi-safe and sudo killed during a failing write"
rm -f "$W/failed" "$W/c/efi-safe.log"
EFI_SAFE_TEST_BIN="$W/fake" efi-safe push "$W/c" > "$W/out" 2>&1 & job=$!
until [ -e "$W/failed" ]; do sleep 0.2; done
# Only the sudo started by this efi-safe; the CI machine has others of its own.
ours=$(pgrep -P "$job" -x sudo) || fail "sudo not found"
ours="$ours $(pgrep -P "$ours" -x sudo || true)"
# shellcheck disable=SC2086
sudo kill -9 "$job" $ours
wait_finished "$W/c" || fail "the write did not complete"
grep -q "were restored" "$W/c/efi-safe.log" || fail "no rollback in the log"
[ "$(hash_dev)" = "$good" ] || fail "partition is damaged"
;;
clone)
efi-safe pull "$EFI" "$W/c"
good=$(hash_dev)
add_files "$W/c"
echo "== hole 5: refuses while a cloned drive with the same UUID is attached"
hdiutil detach "$DISK" >/dev/null
cp "$W/disk.sparseimage" "$W/clone.sparseimage"
# The clone goes first, so that the original comes back under another name.
CLONE=$(hdiutil attach -nomount "$W/clone.sparseimage" | awk 'NR==1{print $1}')
DISK=$(hdiutil attach -nomount "$W/disk.sparseimage" | awk 'NR==1{print $1}')
[ "$(basename "$DISK")s1" != "$EFI" ] || fail "the device name did not change"
diskutil list
refuses "found 2 partitions with UUID" efi-safe push "$W/c"
refuses "found 2 partitions with UUID" efi-safe restore "$W/c"
refuses "found 2 partitions with UUID" efi-safe pull "$(basename "$CLONE")s1" "$W/d"
for _ in 1 2 3 4 5 6; do   # macOS may still be looking at the new disk
  hdiutil detach "$CLONE" >/dev/null 2>&1 && break; sleep 5
done
! diskutil info "$CLONE" >/dev/null 2>&1 || hdiutil detach -force "$CLONE" >/dev/null

echo "== works again once the clone is gone, also under a new device name"
EFI=$(basename "$DISK")s1
[ "$(hash_dev)" = "$good" ] || fail "partition was modified"
efi-safe push "$W/c" "$W/OC"
;;
faults)
efi-safe pull "$EFI" "$W/c"
good=$(hash_dev)
add_files "$W/c"
echo "== rolls back when a write goes wrong"
mkdir "$W/fake"
# A dd that cuts the first write to a device short and reports an error.
cat > "$W/fake/dd" <<F
#!/bin/bash
case "\$*" in *of=/dev/r*)
  if [ ! -e "$W/failed" ]; then touch "$W/failed"; /bin/dd "\$@" count=\$(cat "$W/blocks"); exit 1; fi ;;
esac
exec /bin/dd "\$@"
F
fake_sudo "$W/fake"
chmod +x "$W/fake/"*
echo 2 > "$W/blocks"
EFI_SAFE_TEST_BIN="$W/fake" refuses "were restored" efi-safe push "$W/c"
[ -e "$W/failed" ] || fail "the fault was not injected"
[ "$(hash_dev)" = "$good" ] || fail "rollback did not restore the partition"

echo "== reports a blocked write without alarm"
rm "$W/failed"; printf '#!/bin/bash\ncase "$*" in *of=/dev/r*) exit 1 ;; esac\nexec /bin/dd "$@"\n' > "$W/fake/dd"
EFI_SAFE_TEST_BIN="$W/fake" refuses "did not allow the write" efi-safe push "$W/c"
[ "$(hash_dev)" = "$good" ] || fail "partition was modified"
;;
*) fail "unknown group: $2" ;;
esac
echo "ALL TESTS PASSED: $2"
