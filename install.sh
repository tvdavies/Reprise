#!/bin/bash
set -eu
cd "$(dirname "$0")"
./build.sh -allowProvisioningUpdates -allowProvisioningDeviceRegistration
app="build/Build/Products/Release/Reprise.app"
extension="$app/Contents/Library/SystemExtensions/com.tvdavies.Reprise.Camera.systemextension"
codesign --verify --deep --strict "$app"
codesign --verify --strict "$extension"
test -f "$app/Contents/embedded.provisionprofile"
test "$(plutil -extract CFBundlePackageType raw "$extension/Contents/Info.plist")" = SYSX
if [ -e /Applications/Reprise.app ]; then
    echo "The signed app is in $app. An existing installation was left untouched."
    exit 0
fi
ditto "$app" /Applications/Reprise.app
open /Applications/Reprise.app --args --enable-camera
