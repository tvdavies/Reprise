#!/bin/bash
set -eu
cd "$(dirname "$0")"
xcodegen generate
xcodebuild -project Reprise.xcodeproj -scheme Reprise -configuration Release -destination 'platform=macOS' -derivedDataPath "${DERIVED_DATA:-build}" "$@" build
