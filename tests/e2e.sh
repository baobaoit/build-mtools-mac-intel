#!/bin/bash
# End-to-end test on a virtual disk with a real GPT EFI partition.
# Never touches a physical disk.
# Usage: tests/e2e.sh <dir containing the binaries> <core|guards|faults|dryrun>
set -euo pipefail
export PATH="$1:$PATH" EFI_SAFE_YES=1
W=$(mktemp -d); DISK=
cleanup() { [ -z "$DISK" ] || hdiutil detach -force "$DISK" >/dev/null 2>&1 || true; rm -rf "$W"; }
trap cleanup EXIT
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
chmod +x "$W/trap/"*
REAL_PATH=$PATH
PATH="$W/trap:$REAL_PATH" efi-safe pull "$EFI" "$W/a"
before=$(hash_dev)
add_files "$W/a"
efi-safe check "$W/a"
PATH="$W/trap:$REAL_PATH" efi-safe push "$W/a"
[ ! -e "$W/forbidden" ] || fail "forbidden command used: $(cat "$W/forbidden")"
diskutil info -plist "$EFI" > "$W/info.plist"
[ -z "$(/usr/libexec/PlistBuddy -c 'Print :MountPoint' "$W/info.plist" 2>/dev/null)" ] || fail "$EFI is mounted"

echo "== macOS sees the file and the file system is clean"
sudo /sbin/fsck_msdos -n "/dev/r$EFI"
sudo diskutil mount readOnly "$EFI"
MP=$(diskutil info "$EFI" | sed -n 's/^ *Mount Point: *//p')
sudo diff -r "$W/OC/Kexts" "$MP/EFI/OC/Kexts"
sudo cmp "$W/payload" "$MP/EFI/OC/a long file name.bin"

echo "== unmounts a mounted EFI, then refuses because it changed since pull"
refuses "is mounted; unmounting.*changed since pull" flat efi-safe push "$W/a"

echo "== pulls from an EFI that is mounted"
sudo diskutil mount readOnly "$EFI"
diskutil info -plist "$EFI" | grep -A1 Size
efi-safe pull "$EFI" "$W/m"
mdir -i "$W/m/work.img" ::/EFI/OC/config.plist

echo "== restore brings back the first backup"
efi-safe restore "$W/a"
[ "$(hash_dev)" = "$before" ] || fail "restore mismatch"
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
[ "$(hash_dev)" = "$good" ] || fail "partition was modified"
;;
dryrun)
mkdir "$W/trap"
# A dry run must never reach sudo or unmount anything.
printf '#!/bin/bash\necho "sudo $*" >> "%s"\nexit 1\n' "$W/forbidden" > "$W/trap/sudo"
printf '#!/bin/bash\n[ "$1" != unmount ] || { echo "diskutil $*" >> "%s"; exit 1; }\nexec /usr/sbin/diskutil "$@"\n' "$W/forbidden" > "$W/trap/diskutil"
chmod +x "$W/trap/"*
dry() { PATH="$W/trap:$PATH" efi-safe "$@"; }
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
printf '#!/bin/bash\nexec /usr/bin/sudo /usr/bin/env PATH="$PATH" "$@"\n' > "$W/fake/sudo"
chmod +x "$W/fake/"*
echo 2 > "$W/blocks"
PATH="$W/fake:$PATH" refuses "were restored" efi-safe push "$W/c"
[ -e "$W/failed" ] || fail "the fault was not injected"
[ "$(hash_dev)" = "$good" ] || fail "rollback did not restore the partition"

echo "== reports a blocked write without alarm"
rm "$W/failed"; printf '#!/bin/bash\ncase "$*" in *of=/dev/r*) exit 1 ;; esac\nexec /bin/dd "$@"\n' > "$W/fake/dd"
PATH="$W/fake:$PATH" refuses "did not allow the write" efi-safe push "$W/c"
[ "$(hash_dev)" = "$good" ] || fail "partition was modified"
;;
*) fail "unknown group: $2" ;;
esac
echo "ALL TESTS PASSED: $2"
