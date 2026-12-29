// swift-tools-version:6.0
import PackageDescription

let languageMode: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Runtime",
    platforms: [.macOS(.v15)],
    products: [.library(name: "Runtime", targets: ["Runtime"])],
    dependencies: [
        .package(path: "../Contracts")
    ],
    targets: [
        .target(
            name: "Runtime",
            dependencies: [
                .product(name: "Contracts", package: "Contracts")
            ],
            swiftSettings: languageMode),
        .testTarget(
            name: "RuntimeTests",
            dependencies: [
                "Runtime", .product(name: "Contracts", package: "Contracts"),
            ],
            swiftSettings: languageMode),
    ]
)
