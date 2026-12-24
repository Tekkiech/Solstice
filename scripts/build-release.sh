#!/bin/sh
# Builds a Release of HorizonGlass for Apple silicon, signs it, zips it for a GitHub Release and checks the zip.
# No Developer ID, no notarisation.
#   scripts/build-release.sh [version]     version defaults to MARKETING_VERSION in project.yml
# Output: build/dist/HorizonGlass-<version>-arm64.zip (+ .sha256), or in the folder named by DIST.
#
# Signing: with SIGNING_P12_BASE64 and SIGNING_P12_PASSWORD set (CI secrets, made by
# scripts/make-signing-cert.sh) the app is signed with the project's self-signed certificate, so every
# release has the same code identity: macOS keeps folder permissions across updates, and the in-app
# updater accepts only builds signed with it. Without them the app is signed ad-hoc.
set -eu
cd "$(dirname "$0")/.."

VERSION=${1:-$(sed -n 's/^ *MARKETING_VERSION: "\([0-9.]*\)".*/\1/p' project.yml | head -1)}
BUILD=${BUILD_NUMBER:-$(git rev-list --count HEAD)}
DD=build/Release
OUT=${DIST:-build/dist}
NAME=HorizonGlass-$VERSION-arm64

xcodegen -q
# Settings given here override xcconfig/Signing.local.xcconfig, which may name a personal certificate. The
# destination is generic because one for this Mac would build the screen saver without its arm64e half.
xcodebuild -scheme HorizonGlass -configuration Release -derivedDataPath "$DD" -destination generic/platform=macOS \
    ONLY_ACTIVE_ARCH=NO MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build -quiet

rm -rf "${OUT:?}" && mkdir -p "$OUT"
ditto "$DD/Build/Products/Release/HorizonGlass.app" "$OUT/HorizonGlass.app"

# The screen saver inside is code of its own and has to be signed before the app around it.
sign() { codesign --force "$@" "$OUT/HorizonGlass.app/Contents/PlugIns/HorizonGlass.saver" && codesign --force "$@" "$OUT/HorizonGlass.app"; }

FINGERPRINT=
if [ -n "${SIGNING_P12_BASE64:-}" ]; then
    # A throwaway keychain. The certificate is not trusted on the build machine, which codesign does
    # not need.
    KC=$PWD/build/signing.keychain-db
    KCPW=$(openssl rand -hex 16)
    KEYCHAINS=
    cleanup() {
        [ -z "$KEYCHAINS" ] || security list-keychains -d user -s $KEYCHAINS
        security delete-keychain "$KC" 2>/dev/null || true
        rm -f "$KC" build/signing.p12
    }
    trap cleanup EXIT
    rm -f "$KC"
    (umask 077 && echo "$SIGNING_P12_BASE64" | base64 --decode > build/signing.p12)
    security create-keychain -p "$KCPW" "$KC"
    security unlock-keychain -p "$KCPW" "$KC"
    security import build/signing.p12 -k "$KC" -P "$SIGNING_P12_PASSWORD" -T /usr/bin/codesign >/dev/null
    security set-key-partition-list -S apple-tool:,apple: -s -k "$KCPW" "$KC" >/dev/null
    # On GitHub's runners codesign finds the identity only with the keychain on the search list. On your
    # own Mac it does not need that, so the list is left alone.
    if [ "${GITHUB_ACTIONS:-}" = true ]; then
        KEYCHAINS=$(security list-keychains -d user | xargs)
        security list-keychains -d user -s "$KC" $KEYCHAINS
    fi
    FINGERPRINT=$(security find-identity -p codesigning "$KC" | awk '/"HorizonGlass"/ { print $2; exit }')
    [ -n "$FINGERPRINT" ] || { echo "no HorizonGlass identity in SIGNING_P12_BASE64"; exit 1; }
    sign --keychain "$KC" --sign "$FINGERPRINT"
else
    echo "warning: SIGNING_P12_BASE64 not set, signing ad-hoc"
    sign --sign -
fi

(cd "$OUT" && ditto -c -k --keepParent HorizonGlass.app "$NAME.zip" && shasum -a 256 "$NAME.zip" > "$NAME.zip.sha256")
scripts/check-release.sh "$OUT/$NAME.zip" "$VERSION" "$FINGERPRINT"
