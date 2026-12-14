#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/module-cache
# Command Line Tools omit XCTest. Run the same focused test cases with a tiny
# assertion harness; the test file also works with swift test under full Xcode.
xcrun swiftc -parse-as-library -swift-version 5 -D COMMAND_LINE_CHECKS \
    -module-cache-path "$PWD/build/module-cache" \
    Sources/SignalCore/*.swift Tests/SignalCoreTests/SignalCoreTests.swift \
    Tests/CommandLineRunner.swift -o build/SignalCoreChecks
build/SignalCoreChecks
