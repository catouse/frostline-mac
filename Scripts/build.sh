#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -project Frostline.xcodeproj -scheme Frostline -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$PWD/build/DerivedData" \
    CONFIGURATION_BUILD_DIR="$PWD/build" build "$@"
