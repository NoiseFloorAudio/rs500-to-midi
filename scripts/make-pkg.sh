#!/bin/zsh
# Packages the signed app into a signed .pkg (installs to /Applications), ready to notarize.
# Needs the "Developer ID Installer" identity (visible with `security find-identity -v`, not with -p codesigning).
# Usage: scripts/make-pkg.sh   (run scripts/build-app.sh first)
set -euo pipefail
cd "${0:A:h}/.."
INSTALLER_ID="${INSTALLER_ID:?set INSTALLER_ID to your Developer ID Installer identity}"
OUT="$HOME/Library/Developer/RS500sToMIDI"
NAME="NoiseFloor RS500 to MIDI"
APP="$OUT/$NAME.app"
PLIST="$APP/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$PLIST")"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$PLIST")"
DIST="$OUT/dist"
PKG="$DIST/NoiseFloor-RS500-to-MIDI-$VERSION.pkg"
WORK="$(mktemp -d)"

codesign --verify --strict --deep "$APP"
mkdir -p "$DIST" "$WORK/root"; rm -f "$PKG"
ditto "$APP" "$WORK/root/$NAME.app"
# Not relocatable: the installer must replace /Applications/<name>.app, never some other copy it finds.
pkgbuild --analyze --root "$WORK/root" "$WORK/components.plist" >/dev/null
/usr/libexec/PlistBuddy -c 'Set :0:BundleIsRelocatable false' "$WORK/components.plist"
pkgbuild --root "$WORK/root" --component-plist "$WORK/components.plist" \
  --identifier "$BUNDLE_ID.pkg" --version "$VERSION" --install-location /Applications \
  --sign "$INSTALLER_ID" --timestamp "$PKG" >/dev/null
rm -rf "$WORK"
pkgutil --check-signature "$PKG" | head -4
echo "$PKG"
