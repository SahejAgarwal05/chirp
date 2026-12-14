#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

build_directory="$PWD/build"
app_bundle="$build_directory/iPhone Signal Finder.app"
build_architecture="${BUILD_ARCH:-$(uname -m)}"
mkdir -p "$app_bundle/Contents/MacOS" "$app_bundle/Contents/Resources" "$build_directory/module-cache"
sources=(Sources/SignalCore/*.swift Sources/SignalFinder/*.swift)

echo "Compiling iPhone Signal Finder for $build_architecture (macOS 14+)…"
xcrun swiftc -parse-as-library -swift-version 5 -O \
    -target "$build_architecture-apple-macosx14.0" \
    -module-cache-path "$build_directory/module-cache" \
    -module-name iPhoneSignalFinder \
    -framework SwiftUI -framework AppKit -framework CoreBluetooth -framework Charts \
    "${sources[@]}" -o "$app_bundle/Contents/MacOS/iPhoneSignalFinder"
cp Resources/Info.plist "$app_bundle/Contents/Info.plist"
cp Resources/AppIcon.icns "$app_bundle/Contents/Resources/AppIcon.icns"
codesign --force --sign - --identifier com.local.iphonesignalfinder \
    --options runtime --entitlements Resources/iPhoneSignalFinder.entitlements "$app_bundle"
codesign --verify --deep --strict "$app_bundle"
ditto -c -k --sequesterRsrc --keepParent "$app_bundle" \
    "$build_directory/iPhone-Signal-Finder-macOS-$build_architecture.zip"
echo "Built: $app_bundle"
echo "Run: open \"$app_bundle\""
