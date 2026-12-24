#!/bin/sh
# Checks a release zip the way a user's Mac gets it: checksum, contents, version, architecture, signature.
#   scripts/check-release.sh <zip> <version> [certificate SHA-1]
# With a fingerprint, the app must be signed with that certificate. Without one, any valid signature will
# do and the script prints what the app was signed with. Needs <zip>.sha256 next to the zip.
set -eu
ZIP=$1 VERSION=$2 FINGERPRINT=${3:-}
ID=tech.tekkiech.horizonglass
TMP=$(mktemp -d)
trap 'rm -rf "${TMP:?}"' EXIT
fail() { echo "FAIL  $1"; exit 1; }

(cd "$(dirname "$ZIP")" && shasum -a 256 -c "$(basename "$ZIP").sha256" >/dev/null 2>&1) || fail "checksum"
ditto -x -k "$ZIP" "$TMP"
[ "$(ls -A "$TMP")" = HorizonGlass.app ] || fail "the zip must hold HorizonGlass.app and nothing else"
APP=$TMP/HorizonGlass.app
value() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist"; }
[ "$(value CFBundleIdentifier)" = $ID ] || fail "bundle ID is $(value CFBundleIdentifier)"
[ "$(value CFBundleShortVersionString)" = "$VERSION" ] || fail "version is $(value CFBundleShortVersionString), not $VERSION"
[ "$(value CFBundleDisplayName)" = HorizonGlass ] || fail "display name is $(value CFBundleDisplayName)"
[ "$(lipo -archs "$APP/Contents/MacOS/HorizonGlass")" = arm64 ] || fail "architecture"
[ "$(find "$APP/Contents/MacOS" -type f | wc -l | xargs)" = 1 ] || fail "more than one executable"
SAVER=$APP/Contents/PlugIns/HorizonGlass.saver
[ "$(find "$APP/Contents/PlugIns" -mindepth 1 -maxdepth 1)" = "$SAVER" ] || fail "the app must hold the screen saver and no other plug-in"
# macOS's own process for screen savers is arm64e.
[ "$(lipo -archs "$SAVER/Contents/MacOS/HorizonGlass")" = "arm64 arm64e" ] || fail "architectures of the screen saver"
[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$SAVER/Contents/Info.plist")" = $ID.saver ] || fail "bundle ID of the screen saver"

codesign --verify --strict --deep --all-architectures "$APP" || fail "signature"
if [ -n "$FINGERPRINT" ]; then
    # The same test macOS and the in-app updater apply.
    codesign --verify --strict -R="identifier \"$ID\" and certificate leaf = H\"$FINGERPRINT\"" "$APP" || fail "not signed with certificate $FINGERPRINT"
    codesign --verify --strict -R="identifier \"$ID.saver\" and certificate leaf = H\"$FINGERPRINT\"" "$SAVER" || fail "the screen saver is not signed with certificate $FINGERPRINT"
fi
# Release builds are signed with a certificate that names only the app, never a person.
AUTHORITY=$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=//p' | head -1)
case "$AUTHORITY" in "" | HorizonGlass) ;; *) fail "signed by something other than the HorizonGlass certificate" ;; esac

echo "OK    $(basename "$ZIP"): version $VERSION, build $(value CFBundleVersion), macOS $(value LSMinimumSystemVersion)+, $(du -k "$ZIP" | cut -f1) KB"
codesign -d -r- "$APP" 2>&1 | sed -n 's/^# *//; s/^designated => /      requirement: /p'
sed 's/^/      sha256: /' "$ZIP.sha256"
