#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
swiftc -O -target "$(uname -m)-apple-macosx14.0" App/Engine.swift App/Output.swift Shared/Video.swift App/Processor.swift App/Loop.swift Tests/main.swift -o build/tests
build/tests
swiftc -D CHECK_CAMERA Shared/Video.swift Camera/main.swift -o build/camera-check
build/camera-check
