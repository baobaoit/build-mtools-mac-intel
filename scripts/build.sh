#!/bin/bash
# Build GNU mtools for Intel Macs (x86_64).
# Output: dist/mtools-<version>-macos-x86_64.tar.gz
set -euo pipefail

VERSION=4.0.50
# Same value as the Homebrew formula for this version.
SHA256=7f078accae7551c6b3a316ccd8296357329f7bbbc09583dcd1a2bbaeb081a7a4
URLS="https://ftpmirror.gnu.org/mtools/mtools-$VERSION.tar.gz
https://ftp.gnu.org/gnu/mtools/mtools-$VERSION.tar.gz"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-11.0}"

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD="$ROOT/build"
NAME="mtools-$VERSION-macos-x86_64"
STAGE="$ROOT/dist/$NAME"

[ "$(uname -s)" = Darwin ] || { echo "This script must run on macOS." >&2; exit 1; }

mkdir -p "$BUILD" "$ROOT/dist"
tarball="$BUILD/mtools-$VERSION.tar.gz"
checksum_ok() { echo "$SHA256  $tarball" | shasum -a 256 -c - >/dev/null 2>&1; }

if ! checksum_ok; then
  for url in $URLS; do
    echo "Downloading $url"
    curl -fL --retry 3 --connect-timeout 20 -o "$tarball" "$url" && checksum_ok && break
  done
fi
checksum_ok || { echo "Download failed or checksum mismatch." >&2; exit 1; }

rm -rf "$BUILD/mtools-$VERSION" "$STAGE"
tar -xzf "$tarball" -C "$BUILD"
cd "$BUILD/mtools-$VERSION"
./configure --host=x86_64-apple-darwin --prefix=/usr/local --sysconfdir=/usr/local/etc \
  --without-x --disable-floppyd CC="clang -arch x86_64" LIBS=-liconv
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

file "$STAGE/bin/mtools" | grep -q x86_64
if otool -L "$STAGE/bin/mtools" | tail -n +2 | grep -v '^[[:space:]]*/usr/lib/'; then
  echo "mtools links against a non-system library." >&2; exit 1
fi

cd "$ROOT/dist"
tar -czf "$NAME.tar.gz" "$NAME"
shasum -a 256 "$NAME.tar.gz" > "$NAME.tar.gz.sha256"
echo "Done: dist/$NAME.tar.gz"
