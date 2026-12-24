#!/bin/bash
# Build the throwaway test app. Usage: spike/build.sh <mtools package folder>
set -euo pipefail
cd "$(dirname "$0")"
APP="out/EFI Safe Spike.app"
rm -rf out; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -parse-as-library -swift-version 6 -target x86_64-apple-macos26.0 -O \
  Engine.swift SpikeApp.swift -o "$APP/Contents/MacOS/EFI Safe Spike"
cp -R "$1/bin" "$1/COPYING" "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>EFI Safe Spike</string>
  <key>CFBundleIdentifier</key><string>local.efi-safe.spike</string>
  <key>CFBundleName</key><string>EFI Safe Spike</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
</dict></plist>
P
codesign --force --deep --sign - "$APP"
codesign --verify "$APP"
ditto -c -k --keepParent "$APP" "out/EFI-Safe-Spike.zip"
