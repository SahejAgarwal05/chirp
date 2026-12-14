#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

build_directory="$PWD/build"
app_bundle="$build_directory/Chirp.app"
build_architecture="${BUILD_ARCH:-$(uname -m)}"
mkdir -p "$app_bundle/Contents/MacOS" "$app_bundle/Contents/Resources" "$build_directory/module-cache"
sources=(Sources/ChirpCore/*.swift Sources/Chirp/*.swift)

echo "Compiling Chirp for $build_architecture (macOS 14+)…"
xcrun swiftc -parse-as-library -swift-version 5 -O \
    -target "$build_architecture-apple-macosx14.0" \
    -module-cache-path "$build_directory/module-cache" \
    -module-name Chirp \
    -framework SwiftUI -framework AppKit -framework CoreBluetooth -framework Charts \
    "${sources[@]}" -o "$app_bundle/Contents/MacOS/Chirp"
cp Resources/Info.plist "$app_bundle/Contents/Info.plist"
cp Resources/AppIcon.icns "$app_bundle/Contents/Resources/AppIcon.icns"
codesign --force --sign - --identifier com.local.chirp \
    --options runtime --entitlements Resources/Chirp.entitlements "$app_bundle"
codesign --verify --deep --strict "$app_bundle"
ditto -c -k --sequesterRsrc --keepParent "$app_bundle" \
    "$build_directory/Chirp-macOS-$build_architecture.zip"
echo "Built: $app_bundle"
echo "Run: open \"$app_bundle\""
