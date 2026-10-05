// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "S-Shot",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SShotApp", targets: ["SShotApp"]),
        .library(name: "SShotCore", targets: ["SShotCore"]),
    ],
    targets: [
        .target(name: "SShotCore"),
        .executableTarget(name: "SShotApp", dependencies: ["SShotCore"],
                          swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(name: "SShotCoreTests", dependencies: ["SShotCore"]),
    ]
)
