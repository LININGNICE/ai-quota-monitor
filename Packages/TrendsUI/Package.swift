// swift-tools-version:6.0
import PackageDescription

let languageMode: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "TrendsUI",
    platforms: [.macOS(.v15)],
    products: [.library(name: "TrendsUI", targets: ["TrendsUI"])],
    dependencies: [
        .package(path: "../Contracts"),
        .package(path: "../DesignKit"),
    ],
    targets: [
        .target(
            name: "TrendsUI",
            dependencies: [
                .product(name: "Contracts", package: "Contracts"), .product(name: "DesignKit", package: "DesignKit")
            ],
            swiftSettings: languageMode),
        .executableTarget(
            name: "TrendsUIPreview",
            dependencies: [
                "TrendsUI", .product(name: "Fixtures", package: "Contracts"), .product(name: "DesignKit", package: "DesignKit"),
            ],
            swiftSettings: languageMode),
        .testTarget(
            name: "TrendsUITests",
            dependencies: [
                "TrendsUI", .product(name: "Contracts", package: "Contracts"), .product(name: "Fixtures", package: "Contracts"),
            ],
            swiftSettings: languageMode),
    ]
)
