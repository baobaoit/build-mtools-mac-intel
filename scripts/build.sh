#!/bin/bash
# Build GNU mtools for Intel Macs, on any Mac.
# Usage: scripts/build.sh [x86_64|arm64]   (arm64 only for the tests on a Mac with Apple silicon)
# Output: dist/mtools-<version>-macos-<processor>.tar.gz
set -euo pipefail

ARCH=${1:-x86_64}
case "$ARCH" in x86_64|arm64) ;; *) echo "Unknown processor: $ARCH" >&2; exit 1 ;; esac

VERSION=4.0.50
# Same value as the Homebrew formula for this version.
SHA256=7f078accae7551c6b3a316ccd8296357329f7bbbc09583dcd1a2bbaeb081a7a4
URLS="https://ftpmirror.gnu.org/mtools/mtools-$VERSION.tar.gz
https://ftp.gnu.org/gnu/mtools/mtools-$VERSION.tar.gz"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-11.0}"

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD="$ROOT/build"
NAME="mtools-$VERSION-macos-$ARCH"
STAGE="$ROOT/dist/$NAME"

[ "$(uname -s)" = Darwin ] || { echo "This script must run on macOS." >&2; exit 1; }

mkdir -p "$BUILD" "$ROOT/dist"
tarball="$BUILD/mtools-$VERSION.tar.gz"
checksum_ok() { echo "$SHA256  $tarball" | shasum -a 256 -c - >/dev/null 2>&1; }

if ! checksum_ok; then
  for url in $URLS; do
    echo "Downloading $url"
    curl -fL --retry 3 --connect-timeout 20 --max-time 40 -o "$tarball" "$url" && checksum_ok && break
  done
fi
checksum_ok || { echo "Download failed or checksum mismatch." >&2; exit 1; }

rm -rf "$BUILD/mtools-$VERSION" "$STAGE"
tar -xzf "$tarball" -C "$BUILD"
cd "$BUILD/mtools-$VERSION"
./configure --host="$ARCH-apple-darwin" --prefix=/usr/local --sysconfdir=/usr/local/etc \
  --without-x --disable-floppyd CC="clang -arch $ARCH" LIBS=-liconv
make

# mtools is a single binary that picks its command from the name it is run as.
mkdir -p "$STAGE/bin"
install -m 755 mtools "$STAGE/bin/mtools"
for cmd in mattrib mbadblocks mcat mcd mcopy mdel mdeltree mdir mdu mformat minfo \
           mlabel mmd mmove mpartition mrd mren mshortname mshowfat mtoolstest mtype mzip; do
  ln -s mtools "$STAGE/bin/$cmd"
done
install -m 755 "$ROOT/scripts/efi-safe" "$STAGE/bin/efi-safe"
cp COPYING "$ROOT/README.md" "$STAGE/"

"$ROOT/scripts/check-arch.sh" "$ARCH" "$STAGE/bin"
if otool -L "$STAGE/bin/mtools" | tail -n +2 | grep -v '^[[:space:]]*/usr/lib/'; then
  echo "mtools links against a non-system library." >&2; exit 1
fi

cd "$ROOT/dist"
tar -czf "$NAME.tar.gz" "$NAME"
shasum -a 256 "$NAME.tar.gz" > "$NAME.tar.gz.sha256"
echo "Done: dist/$NAME.tar.gz"
