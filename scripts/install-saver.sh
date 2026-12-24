#!/bin/sh
# Builds the screen saver, gives it a look and puts it where macOS finds it.
#   scripts/install-saver.sh [look.conf] [folder]
# look.conf   a settings file or a preset. Default: the look HorizonGlass dev is set to.
# folder      default: ~/Library/Screen Savers
# It never chooses the screen saver for you. Do that in System Settings › Wallpaper › Screen Saver… › Other.
# To remove it, right-click it there and choose Delete.
set -eu
cd "$(dirname "$0")/.."

LOOK=${1:-$HOME/Library/Application Support/HorizonGlass dev/HorizonGlass.conf}
FOLDER=${2:-$HOME/Library/Screen Savers}
[ -f "$LOOK" ] || { echo "There is no look at $LOOK"; exit 1; }

xcodegen -q
# A generic destination, because one for this Mac would leave out arm64e.
mkdir -p build
xcodebuild -quiet -scheme HorizonGlass -configuration Release -derivedDataPath build/DerivedData -destination generic/platform=macOS build 2>build/saver.log || { cat build/saver.log; exit 1; }
PRODUCTS=build/DerivedData/Build/Products/Release
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
SAVER=$STAGE/HorizonGlass.saver
ditto "$PRODUCTS/HorizonGlass.saver" "$SAVER"

INSIDE=$SAVER/Contents/Resources
mkdir -p "$INSIDE"
cp "$LOOK" "$INSIDE/Look.conf"
# The picture on its tile in System Settings.
"$PRODUCTS/hgtool" render "$INSIDE/thumbnail.png" --look "$LOOK" --hour 10.5 --size 180x116 >/dev/null
"$PRODUCTS/hgtool" render "$INSIDE/thumbnail@2x.png" --look "$LOOK" --hour 10.5 --size 360x232 >/dev/null
codesign --force --sign - "$SAVER"
codesign --verify --strict "$SAVER"

mkdir -p "$FOLDER"
rm -rf "$FOLDER/HorizonGlass.saver"
mv "$SAVER" "$FOLDER/"
echo "Installed $FOLDER/HorizonGlass.saver"
if pgrep -qx legacyScreenSaver; then echo "macOS may still have an older copy loaded. To make it forget: killall legacyScreenSaver"; fi
