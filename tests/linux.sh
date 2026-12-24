#!/bin/bash
# Run groups of tests/e2e.sh on Linux. efi-safe and the test itself are not changed:
# commands that exist only on macOS are replaced by tests/linux/mac.py, and bash is
# version 3.2, as on a Mac. What the real diskutil, sudo, password dialog and drives do
# is tested by the same script on macOS.
# Needs root, but changes nothing outside a private view of the system.
# Usage: sudo tests/linux.sh [group...]
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
ALL=(guards dryrun faults clone crash)

# In a private view of the system: run one group as a normal user who may use sudo.
if [ "${1:-}" = --private ]; then
  O=$2
  mount --make-rprivate /
  mount -t overlay overlay -o "lowerdir=/usr,upperdir=$O/usr,workdir=$O/usr-work" /usr
  mount -t overlay overlay -o "lowerdir=/etc,upperdir=$O/etc,workdir=$O/etc-work" /etc
  mount -t tmpfs tmpfs /run; mkdir -m 777 /run/fakemac
  mount --bind /usr/bin/bash-3.2 /usr/bin/bash
  cd "$O/repo"
  setpriv --reuid nobody --regid nogroup --clear-groups \
    env -i HOME="$O/tmp" TMPDIR="$O/tmp" USER=nobody PATH=/usr/bin:/bin:/usr/sbin:/sbin \
    tests/e2e.sh "$O/repo/scripts" "$3"
  exit
fi

[ "$(id -u)" = 0 ] || { echo "Run this with sudo" >&2; exit 2; }
W=$(mktemp -d); chmod 755 "$W"; trap 'rm -rf "$W"' EXIT

# bash 3.2 and the libraries it needs, from Ubuntu.
KEPT=/var/tmp/efi-safe-bash-3.2; mkdir -p "$KEPT" "$W/bash"
get() { # get <address> <sha256>
  local file; file="$KEPT/$(basename "$1")"
  echo "$2  $file" | sha256sum -c --status 2>/dev/null || curl -fsS --retry 3 -o "$file" "$1"
  echo "$2  $file" | sha256sum -c --status || { echo "Unexpected content: $1" >&2; exit 1; }
  dpkg-deb -x "$file" "$W/bash"
}
get http://old-releases.ubuntu.com/ubuntu/pool/main/b/bash/bash_3.2-5ubuntu1_amd64.deb fe15a51dc70b4b0d5ed0556c670ffdf5b0297bb509480f22336684ee156b1d30
get http://archive.ubuntu.com/ubuntu/pool/universe/n/ncurses/libncurses5_6.3-2_amd64.deb d9b8efb37a056e01c46d93c7ef6977aa04ad2586978137d9a3954c15ad5d14c3
get http://archive.ubuntu.com/ubuntu/pool/universe/n/ncurses/libtinfo5_6.3-2_amd64.deb d2597b5aec92a930cf549e1b429ad892595813e72ec7814685ea146a9fb715e5

prepare() { # prepare <dir>: what the private view of the system adds
  local lib="$1/usr/lib/x86_64-linux-gnu" t
  mkdir -p "$1"/{usr/{bin,sbin,libexec},usr-work,etc/sudoers.d,etc-work,repo,tmp} "$lib"
  for t in uname stat dd; do cp "/usr/bin/$t" "$1/usr/bin/$t.real"; done
  for t in bin/{uname,stat,dd,caffeinate,hdiutil,plutil} sbin/{diskutil,fsck_msdos} libexec/PlistBuddy; do
    install -m 755 "$ROOT/tests/linux/mac.py" "$1/usr/$t"
  done
  find "$W/bash" -name 'lib*.so.5*' -exec cp -a {} "$lib/" \;
  cp "$W/bash/bin/bash" "$1/usr/bin/bash-3.2"
  echo 'nobody ALL=(ALL) NOPASSWD: ALL' > "$1/etc/sudoers.d/efi-safe-test"
  chmod 440 "$1/etc/sudoers.d/efi-safe-test"
  cp -R "$ROOT/scripts" "$ROOT/tests" "$1/repo/"; chown -R nobody "$1/repo" "$1/tmp"
}
run_group() { # run_group <group>: its last line says how it ended
  local start code=0; start=$(date +%s)
  prepare "$W/$1"
  unshare --mount --pid --fork --mount-proc --kill-child \
    "$ROOT/tests/linux.sh" --private "$W/$1" "$1" > "$W/$1.log" 2>&1 </dev/null || code=$?
  # The test must have reached its end, not only have returned 0.
  grep -q "^ALL TESTS PASSED: $1\$" "$W/$1.log" || code=1
  echo "$1: exit $code after $(($(date +%s) - start)) s" >> "$W/$1.log"
  return "$code"
}

[ $# -gt 0 ] || set -- "${ALL[@]}"
FAILED=0 PIDS=()
for g; do run_group "$g" & PIDS+=($!); done
for p in "${PIDS[@]}"; do wait "$p" || FAILED=1; done
for g; do
  if grep -q "^$g: exit 0 " "$W/$g.log"; then grep '^== ' "$W/$g.log" || true; else cat "$W/$g.log"; fi
  tail -1 "$W/$g.log"
done
[ "$FAILED" = 0 ] && echo "ALL LINUX TESTS PASSED"
exit "$FAILED"
