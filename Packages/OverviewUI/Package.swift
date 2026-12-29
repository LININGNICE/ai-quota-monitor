// swift-tools-version:6.0
import PackageDescription

let languageMode: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "OverviewUI",
    platforms: [.macOS(.v15)],
    products: [.library(name: "OverviewUI", targets: ["OverviewUI"])],
    dependencies: [
        .package(path: "../Contracts"),
        .package(path: "../DesignKit"),
    ],
    targets: [
        .target(
            name: "OverviewUI",
            dependencies: [
                .product(name: "Contracts", package: "Contracts"), .product(name: "DesignKit", package: "DesignKit")
            ],
            swiftSettings: languageMode),
        .executableTarget(
            name: "OverviewUIPreview",
            dependencies: [
                "OverviewUI", .product(name: "Fixtures", package: "Contracts"), .product(name: "DesignKit", package: "DesignKit"),
            ],
            swiftSettings: languageMode),
        .testTarget(
            name: "OverviewUITests",
            dependencies: [
                "OverviewUI", .product(name: "Contracts", package: "Contracts"), .product(name: "Fixtures", package: "Contracts"),
            ],
            swiftSettings: languageMode),
    ]
)
