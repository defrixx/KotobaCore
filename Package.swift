// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "KotobaCore",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "KotobaCoreCore",
            targets: ["KotobaCoreCore"]
        ),
        .executable(
            name: "KotobaCore",
            targets: ["KotobaCoreApp"]
        ),
        .executable(
            name: "KotobaCoreCoreTestRunner",
            targets: ["KotobaCoreCoreTestRunner"]
        ),
        .executable(
            name: "KotobaCoreDictionaryTool",
            targets: ["KotobaCoreDictionaryTool"]
        )
    ],
    targets: [
        .target(
            name: "KotobaCoreCore",
            swiftSettings: [
                .define("DEBUG", .when(configuration: .debug)),
                .define("SWIFT_PACKAGE")
            ]
        ),
        .executableTarget(
            name: "KotobaCoreApp",
            dependencies: ["KotobaCoreCore"],
            resources: [
                .process("Resources")
            ],
            swiftSettings: [
                .define("DEBUG", .when(configuration: .debug)),
                .define("SWIFT_PACKAGE")
            ]
        ),
        .executableTarget(
            name: "KotobaCoreCoreTestRunner",
            dependencies: ["KotobaCoreCore"],
            swiftSettings: [
                .define("DEBUG", .when(configuration: .debug))
            ]
        ),
        .executableTarget(
            name: "KotobaCoreDictionaryTool",
            dependencies: ["KotobaCoreCore"]
        )
    ]
)
