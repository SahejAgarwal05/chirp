// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "iPhoneSignalFinder",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "iPhoneSignalFinder", targets: ["SignalFinder"])],
    targets: [
        .target(name: "SignalCore"),
        .executableTarget(name: "SignalFinder", dependencies: ["SignalCore"]),
        .testTarget(name: "SignalCoreTests", dependencies: ["SignalCore"])
    ]
)
