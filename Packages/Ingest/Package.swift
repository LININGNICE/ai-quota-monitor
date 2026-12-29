// swift-tools-version:6.0
import PackageDescription

let languageMode: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Ingest",
    platforms: [.macOS(.v15)],
    products: [.library(name: "Ingest", targets: ["Ingest"])],
    dependencies: [
        .package(path: "../Contracts"),
        .package(path: "../Zstd"),
    ],
    targets: [
        .target(
            name: "Ingest",
            dependencies: [
                .product(name: "Contracts", package: "Contracts"), .product(name: "SQLiteKit", package: "Contracts"),
                .product(name: "Zstd", package: "Zstd"),
            ],
            swiftSettings: languageMode),
        .testTarget(
            name: "IngestTests",
            dependencies: [
                "Ingest", .product(name: "Contracts", package: "Contracts"),
            ],
            swiftSettings: languageMode),
    ]
)
