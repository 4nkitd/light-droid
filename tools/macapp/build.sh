#!/bin/sh
# Builds Tinydroid.app: native AppKit window (Tinydroid) + engine (tinydroid-engine) + Android image.
set -eu
cd "$(dirname "$0")/../.."
APP=build/Tinydroid.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -O -swift-version 5 tools/macapp/TinydroidApp.swift -o "$APP/Contents/MacOS/Tinydroid"
cp target/release/tinydroid "$APP/Contents/MacOS/tinydroid-engine"
cp -R image "$APP/Contents/Resources/image"
cp tools/macapp/Info.plist "$APP/Contents/Info.plist"
if [ -f tools/macapp/AppIcon.icns ]; then cp tools/macapp/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "built $APP"
