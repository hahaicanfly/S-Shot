// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "S-Shot",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "SShotApp", targets: ["SShotApp"]),
        .library(name: "SShotCore", targets: ["SShotCore"]),
        .library(name: "SShotRecordCore", targets: ["SShotRecordCore"]),
    ],
    targets: [
        .target(name: "SShotCore"),
        // F-013: screen recording / GIF logic lives apart from screenshots; SShotCore never imports it.
        .target(name: "SShotRecordCore", dependencies: ["SShotCore"]),
        .target(name: "SShotRecord", dependencies: ["SShotRecordCore"],
                swiftSettings: [.swiftLanguageMode(.v6)]),
        .executableTarget(name: "SShotApp", dependencies: ["SShotCore", "SShotRecordCore", "SShotRecord"],
                          swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(name: "SShotCoreTests", dependencies: ["SShotCore"]),
        .testTarget(name: "SShotRecordCoreTests", dependencies: ["SShotRecordCore"]),
        .testTarget(name: "SShotRecordTests", dependencies: ["SShotRecord"]),
    ]
)
