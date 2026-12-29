// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "DesignKit",
    platforms: [.macOS(.v15)],
    products: [.library(name: "DesignKit", targets: ["DesignKit"])],
    dependencies: [.package(path: "../Contracts")],
    targets: [
        .target(
            name: "DesignKit", dependencies: [.product(name: "Contracts", package: "Contracts")],
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "DesignKitTests", dependencies: ["DesignKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
