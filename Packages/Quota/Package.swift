// swift-tools-version:6.0
import PackageDescription

let languageMode: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Quota",
    platforms: [.macOS(.v15)],
    products: [.library(name: "Quota", targets: ["Quota"])],
    dependencies: [
        .package(path: "../Contracts"),
    ],
    targets: [
        .target(
            name: "Quota",
            dependencies: [
                .product(name: "Contracts", package: "Contracts"), .product(name: "SQLiteKit", package: "Contracts")
            ],
            swiftSettings: languageMode),
        .testTarget(
            name: "QuotaTests",
            dependencies: [
                "Quota", .product(name: "Contracts", package: "Contracts"), .product(name: "SQLiteKit", package: "Contracts"),
            ],
            swiftSettings: languageMode),
    ]
)
