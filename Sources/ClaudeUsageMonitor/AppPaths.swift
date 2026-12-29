import Foundation

/// 各类文件的位置。环境变量只用于测试与验收，平时都用默认位置。
struct AppPaths: Sendable {
    private static let dataDirectoryKey = "CUM_DATA_DIR"
    /// 是否用环境变量换了数据目录；只在测试与验收时出现。
    static var usesCustomDataDirectory: Bool { ProcessInfo.processInfo.environment[dataDirectoryKey] != nil }

    /// 用户的个人目录，Codex、Antigravity 等的记录都在它下面。
    let home: URL
    let claudeDirectory: URL
    let claudeConfigFile: URL
    let dataDirectory: URL

    var projects: URL { claudeDirectory.appending(path: "projects") }
    var settings: URL { claudeDirectory.appending(path: "settings.json") }
    var usageDatabase: URL { dataDirectory.appending(path: "usage.sqlite") }
    var quotaDatabase: URL { dataDirectory.appending(path: "quota.sqlite") }

    static func resolve(environment: [String: String] = ProcessInfo.processInfo.environment) -> AppPaths {
        let home = URL.homeDirectory
        let custom = environment["CLAUDE_CONFIG_DIR"].map { URL(filePath: $0) }
        return AppPaths(
            home: home,
            claudeDirectory: custom ?? home.appending(path: ".claude"),
            claudeConfigFile: (custom ?? home).appending(path: ".claude.json"),
            dataDirectory: environment[dataDirectoryKey].map { URL(filePath: $0) }
                ?? .applicationSupportDirectory.appending(path: "ClaudeUsageMonitor"))
    }
}
