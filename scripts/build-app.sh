#!/bin/zsh
# Builds, assembles and signs "NoiseFloor RS500 to MIDI.app". Signs ad hoc unless IDENTITY is set.
# Usage: scripts/build-app.sh   (BUNDLE_ID and IDENTITY can be overridden via the environment)
set -euo pipefail
cd "${0:A:h}/.."

BUNDLE_ID="${BUNDLE_ID:-com.noisefloor.rs500-to-midi}"
IDENTITY="${IDENTITY:--}"
VERSION="0.3.0"
OUT="$HOME/Library/Developer/RS500sToMIDI"
NAME="NoiseFloor RS500 to MIDI"
APP="$OUT/$NAME.app"

swift build -c release --scratch-path "$OUT/build"
BIN="$(swift build -c release --scratch-path "$OUT/build" --show-bin-path)/RS500sToMIDI"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$NAME"
cp Resources/AppIcon.icns Resources/MenuBarTemplate.png Resources/MenuBarTemplate@2x.png "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>$NAME</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleDisplayName</key><string>$NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
if [[ "$IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP"
else
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"
echo "$APP"
