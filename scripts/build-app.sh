#!/bin/bash
# Build dist/BaoEFI.zip, the app with efi-safe and mtools inside, for Intel Macs. macOS only, no Xcode project.
# Usage: scripts/build-app.sh <unpacked mtools package>
set -euo pipefail
MTOOLS=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  # shellcheck source=tests/watchdog.sh
  . tests/watchdog.sh
  watchdog 780   # the CI step is stopped after 15 minutes, without its log
fi
VERSION=${BAOEFI_VERSION:-0.1.0}
APP=dist/BaoEFI.app
rm -rf "$APP" dist/BaoEFI.zip; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Without --arch, a Mac with Apple silicon would build for itself.
swift build --package-path App -c release --arch x86_64 --product BaoEFI
cp "$(swift build --package-path App -c release --arch x86_64 --show-bin-path)/BaoEFI" "$APP/Contents/MacOS/"
cp -R "$MTOOLS/bin" "$APP/Contents/Resources/"
cp "$MTOOLS/COPYING" "$APP/Contents/Resources/mtools-license.txt"
cat > "$APP/Contents/Resources/mtools-readme.txt" <<'T'
This app contains GNU mtools as separate programs in the folder "bin".
mtools is free software under the GNU General Public License, version 3 or later;
see mtools-license.txt. Its source code: https://ftp.gnu.org/gnu/mtools/
T
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>BaoEFI</string>
  <key>CFBundleIdentifier</key><string>io.github.baobaoit.baoefi</string>
  <key>CFBundleName</key><string>BaoEFI</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticTermination</key><false/>
  <key>NSSupportsSuddenTermination</key><false/>
</dict></plist>
P
plutil -lint "$APP/Contents/Info.plist"
scripts/check-arch.sh x86_64 "$APP"

# Signed only for this Mac's checks: there is no Apple Developer account behind this app.
find "$APP/Contents/Resources/bin" -type f -perm -u+x -print0 | while IFS= read -r -d '' tool; do
  if file -b "$tool" | grep -q Mach-O; then codesign --force --sign - "$tool"; fi
done
codesign --force --sign - "$APP"
codesign --verify "$APP"
ditto -c -k --keepParent "$APP" dist/BaoEFI.zip
echo "Built dist/BaoEFI.zip"
