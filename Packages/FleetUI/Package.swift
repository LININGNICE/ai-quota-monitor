// swift-tools-version:6.0
import PackageDescription

let languageMode: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "FleetUI",
    platforms: [.macOS(.v15)],
    products: [.library(name: "FleetUI", targets: ["FleetUI"])],
    dependencies: [
        .package(path: "../Contracts"),
        .package(path: "../DesignKit"),
    ],
    targets: [
        .target(
            name: "FleetUI",
            dependencies: [
                .product(name: "Contracts", package: "Contracts"), .product(name: "DesignKit", package: "DesignKit")
            ],
            swiftSettings: languageMode),
        .executableTarget(
            name: "FleetUIPreview",
            dependencies: [
                "FleetUI", .product(name: "Fixtures", package: "Contracts"), .product(name: "DesignKit", package: "DesignKit"),
            ],
            swiftSettings: languageMode),
        .testTarget(
            name: "FleetUITests",
            dependencies: [
                "FleetUI", .product(name: "Contracts", package: "Contracts"), .product(name: "Fixtures", package: "Contracts"),
            ],
            swiftSettings: languageMode),
    ]
)
