#!/bin/zsh
# Packages the built app into a .dmg (drag-to-Applications), signed if IDENTITY is set.
# Usage: scripts/make-dmg.sh   (run scripts/build-app.sh first)
set -euo pipefail
cd "${0:A:h}/.."
IDENTITY="${IDENTITY:-}"
OUT="$HOME/Library/Developer/RS500sToMIDI"
NAME="NoiseFloor RS500 to MIDI"
APP="$OUT/$NAME.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DIST="$OUT/dist"
DMG="$DIST/NoiseFloor-RS500-to-MIDI-$VERSION.dmg"
STAGE="$(mktemp -d)"

codesign --verify --strict --deep "$APP"
mkdir -p "$DIST"; rm -f "$DMG"
ditto "$APP" "$STAGE/$NAME.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG"
rm -rf "$STAGE"
if [[ -n "$IDENTITY" ]]; then
  codesign --force --timestamp --sign "$IDENTITY" "$DMG"
  codesign --verify --strict "$DMG"
fi
echo "$DMG"
