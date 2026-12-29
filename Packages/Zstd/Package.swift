// swift-tools-version:6.0
import PackageDescription

let languageMode: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Zstd",
    platforms: [.macOS(.v15)],
    products: [.library(name: "Zstd", targets: ["Zstd"])],
    targets: [
        .target(name: "Zstd", swiftSettings: languageMode),
        .executableTarget(name: "ZstdCheck", dependencies: ["Zstd"], swiftSettings: languageMode),
        .testTarget(name: "ZstdTests", dependencies: ["Zstd"], swiftSettings: languageMode),
    ]
)
