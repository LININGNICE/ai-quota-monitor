// swift-tools-version:6.0
import PackageDescription

let modules = ["Contracts", "DesignKit", "Ingest", "Quota", "Runtime", "OverviewUI", "TrendsUI", "FleetUI"]

let package = Package(
    name: "ClaudeUsageMonitor",
    platforms: [.macOS(.v15)],
    dependencies: modules.map { .package(path: "Packages/\($0)") },
    targets: [
        .executableTarget(
            name: "ClaudeUsageMonitor", dependencies: modules.map { .product(name: $0, package: $0) },
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "AppTests",
            dependencies: ["ClaudeUsageMonitor", .product(name: "Fixtures", package: "Contracts")],
            swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
