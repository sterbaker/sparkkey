// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AICore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "AICore", targets: ["AICore"]),
        .executable(name: "AICoreCheck", targets: ["AICoreCheck"]),
    ],
    targets: [
        .target(
            name: "AICore",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .executableTarget(
            name: "AICoreCheck",
            dependencies: ["AICore"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "AICoreTests",
            dependencies: ["AICore"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
