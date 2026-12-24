#!/bin/bash
# Run the tests of the app on a Mac, including the whole flow on a virtual disk.
# Never touches a physical disk.
# Usage: tests/app.sh <dir containing the mtools binaries>
set -euo pipefail
BIN=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
W=$(mktemp -d); DISK=
cleanup() { [ -z "$DISK" ] || hdiutil detach -force "$DISK" >/dev/null 2>&1 || true; sudo rm -rf "$W"; }
trap cleanup EXIT
# shellcheck source=tests/watchdog.sh
. tests/watchdog.sh
watchdog 2100   # the CI step is stopped after 37 minutes
hdiutil create -size 4g -type SPARSE -layout NONE "$W/disk" >/dev/null
DISK=$(hdiutil attach -nomount "$W/disk.sparseimage" | awk 'NR==1{print $1}')
diskutil info "$DISK" | grep -Eq 'Virtual: +Yes|Disk Image' || { echo "$DISK is not a virtual disk" >&2; exit 1; }
diskutil partitionDisk "$DISK" GPT JHFS+ baoefi 100% >/dev/null

# Nobody can type a password here. The real dialog is tested by "e2e.sh dialog".
mkdir "$W/fake"
# shellcheck disable=SC2016
printf '#!/bin/bash\nwhile [ "$1" = -e ]; do shift 2; done\nexec sudo "$@"\n' > "$W/fake/osascript"
chmod +x "$W/fake/osascript"
mkdir "$W/My files"
# efi-safe prefers the commands of macOS, except for the ones in this folder.
export EFI_SAFE_TEST_BIN="$W/fake"
export BAOEFI_LIVE_TESTS=1 BAOEFI_TEST_FOLDER="$W/My files" BAOEFI_TEST_PATH="$W/fake:$BIN:/usr/bin:/bin:/usr/sbin:/sbin"
BAOEFI_TEST_DISK=$(basename "$DISK"); export BAOEFI_TEST_DISK
swift test --package-path App
