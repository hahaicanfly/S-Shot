// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "S-Shot",
    // F-014: UI text lives in each target's Resources/<lang>.lproj; English is the fallback.
    defaultLocalization: "en",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "SShotApp", targets: ["SShotApp"]),
        .library(name: "SShotCore", targets: ["SShotCore"]),
        .library(name: "SShotRecordCore", targets: ["SShotRecordCore"]),
    ],
    targets: [
        .target(name: "SShotCore", resources: [.process("Resources")]),
        // F-013: screen recording / GIF logic lives apart from screenshots; SShotCore never imports it.
        .target(name: "SShotRecordCore", dependencies: ["SShotCore"], resources: [.process("Resources")]),
        .target(name: "SShotRecord", dependencies: ["SShotRecordCore"], resources: [.process("Resources")],
                swiftSettings: [.swiftLanguageMode(.v6)]),
        .executableTarget(name: "SShotApp", dependencies: ["SShotCore", "SShotRecordCore", "SShotRecord"],
                          resources: [.process("Resources")],
                          swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(name: "SShotCoreTests", dependencies: ["SShotCore"]),
        .testTarget(name: "SShotRecordCoreTests", dependencies: ["SShotRecordCore"]),
        .testTarget(name: "SShotRecordTests", dependencies: ["SShotRecord"]),
    ]
)
