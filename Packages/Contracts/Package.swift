// swift-tools-version:6.0
import PackageDescription

let languageMode: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Contracts",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "Contracts", targets: ["Contracts"]),
        .library(name: "SQLiteKit", targets: ["SQLiteKit"]),
        .library(name: "Fixtures", targets: ["Fixtures"]),
    ],
    targets: [
        .target(name: "Contracts", swiftSettings: languageMode),
        .target(name: "SQLiteKit", swiftSettings: languageMode),
        .target(name: "Fixtures", dependencies: ["Contracts"], swiftSettings: languageMode),
        .testTarget(name: "ContractsTests", dependencies: ["Contracts", "SQLiteKit"], swiftSettings: languageMode),
    ]
)
