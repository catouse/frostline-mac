#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
probe="$PWD/build/verification/FrostlineProbe.app/Contents"
mkdir -p "$probe/MacOS" "$probe/Resources"
cp Frostline/Rendering/SnowShaders.metal.txt "$probe/Resources/"
plutil -create xml1 "$probe/Info.plist"
plutil -insert CFBundleIdentifier -string local.frostline.desktop-probe "$probe/Info.plist"
plutil -insert CFBundleExecutable -string Probe "$probe/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$probe/Info.plist"
plutil -insert LSUIElement -bool true "$probe/Info.plist"
xcrun swiftc -O -whole-module-optimization -target arm64-apple-macos14.0 -parse-as-library \
    Verification/WindowFixture.swift -o build/verification/WindowFixture
xcrun swiftc -O -whole-module-optimization -target arm64-apple-macos14.0 -parse-as-library \
    -D FROSTLINE_PROBE Frostline/Core/*.swift Frostline/Simulation/*.swift Frostline/Rendering/*.swift \
    Frostline/Application/{ScreenOverlay,SnowDesktop,WindowList}.swift Verification/DesktopProbe.swift \
    -o "$probe/MacOS/Probe"
"$probe/MacOS/Probe" "$PWD/build/verification/WindowFixture"
if [[ -d build/Frostline.app ]]; then
    xcrun swiftc -parse-as-library Frostline/Core/SharedTypes.swift Frostline/Controls/SnowPreferences.swift \
        Verification/ReleaseLaunch.swift -o build/verification/ReleaseLaunch
    build/verification/ReleaseLaunch "$PWD/build/Frostline.app"
fi
