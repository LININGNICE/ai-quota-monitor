import Contracts
import Foundation

/// 查找各家的命令行工具。
public enum CLILocator {
    private static let codexBundled = [
        "ChatGPT.app/Contents/Resources/codex-cli/bin/codex", "ChatGPT.app/Contents/Resources/codex",
        "Codex.app/Contents/Resources/codex",
    ]
    private static let systemFolders = ["/opt/homebrew/bin", "/usr/local/bin"]
    private static let homeFolders = [".local/bin", ".npm-global/bin"]

    /// 依次检查用户指定的位置和常见安装位置；都没有时返回 nil。
    public static func locate(_ vendor: AIVendor, custom: URL?) -> URL? {
        locate(
            vendor, custom: custom, home: FileManager.default.homeDirectoryForCurrentUser,
            applications: URL(filePath: "/Applications"), systemFolders: systemFolders)
    }

    /// 可注入各个目录的查找，供测试使用。
    static func locate(
        _ vendor: AIVendor, custom: URL?, home: URL, applications: URL, systemFolders: [String]
    ) -> URL? {
        let name: String
        var candidates = [custom].compactMap { $0 }
        switch vendor {
        case .claude: return ClaudeCLILocator.locate(custom: custom)
        case .gpt:
            name = "codex"
            // 桌面应用会自动更新，比单独安装的命令新，所以先用它自带的。
            candidates += codexBundled.map { applications.appending(path: $0) }
        case .gemini: name = "agy"
        case .deepseek, .local: return nil
        }
        candidates += homeFolders.map { home.appending(path: "\($0)/\(name)") }
        candidates += systemFolders.map { URL(filePath: "\($0)/\(name)") }
        return candidates.first(where: ClaudeCLILocator.isRunnable)
    }
}
