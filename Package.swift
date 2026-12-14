// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Chirp",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Chirp", targets: ["Chirp"])],
    targets: [
        .target(name: "ChirpCore"),
        .executableTarget(name: "Chirp", dependencies: ["ChirpCore"]),
        .testTarget(name: "ChirpCoreTests", dependencies: ["ChirpCore"])
    ]
)
