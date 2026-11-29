#!/usr/bin/env bash
# Build Tally.app (release) with its icon. No Xcode needed: Command Line Tools are enough.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
APP=build/Tally.app
rm -rf "$APP" build/Tally.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/Tally.iconset
cp .build/release/Tally "$APP/Contents/MacOS/Tally"

for s in 16 32 128 256 512; do
  sips -z $s $s assets/icon-1024.png --out "build/Tally.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) assets/icon-1024.png --out "build/Tally.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns build/Tally.iconset -o "$APP/Contents/Resources/AppIcon.icns"

VERSION=$(git describe --tags --always 2>/dev/null || echo 0.1.0)
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Tally</string>
  <key>CFBundleDisplayName</key><string>Tally</string>
  <key>CFBundleIdentifier</key><string>com.manelfideles.tally</string>
  <key>CFBundleExecutable</key><string>Tally</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCameraUsageDescription</key><string>Tally uses the camera to take your daily progress photo. Photos stay on this Mac.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "built $APP"
