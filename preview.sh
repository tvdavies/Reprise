#!/bin/bash
set -eu
cd "$(dirname "$0")"
DERIVED_DATA="$PWD/build/preview" ./build.sh CODE_SIGNING_ALLOWED=NO
app="$PWD/build/Reprise Preview.app"
mkdir -p "$app/Contents/MacOS"
src="$PWD/build/preview/Build/Products/Release/Reprise.app/Contents"
cp "$src/MacOS/Reprise" "$app/Contents/MacOS/"
cp "$src/Info.plist" "$app/Contents/"
plutil -replace CFBundleIdentifier -string com.tvdavies.Reprise.Preview "$app/Contents/Info.plist"
plutil -replace CFBundleName -string 'Reprise Preview' "$app/Contents/Info.plist"
plutil -insert RepriseLocalPreview -bool YES "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
