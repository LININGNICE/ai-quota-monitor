import Contracts
import Foundation

/// 查找本机的 `claude` 命令。
public enum ClaudeCLILocator {
    private static let userRelativePaths = [".local/bin/claude"]
    private static let systemPaths = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    private static let fallbackRelativePaths = [".claude/local/claude", ".npm-global/bin/claude"]
    private static let bundledRelativeRoot = "Library/Application Support/Claude/claude-code"
    private static let bundledBinary = "claude.app/Contents/MacOS/claude"

    /// 依次检查用户指定的位置、常见安装位置和桌面应用自带的版本；都没有时返回 nil。
    public static func locate(custom: URL?) -> URL? {
        locate(custom: custom, home: FileManager.default.homeDirectoryForCurrentUser, systemPaths: systemPaths)
    }

    /// 可注入主目录和系统路径的查找，供测试使用。
    static func locate(custom: URL?, home: URL, systemPaths: [String]) -> URL? {
        var candidates: [URL] = []
        if let custom { candidates.append(custom) }
        candidates += userRelativePaths.map { home.appendingPathComponent($0) }
        candidates += systemPaths.map { URL(fileURLWithPath: $0) }
        candidates += fallbackRelativePaths.map { home.appendingPathComponent($0) }
        return candidates.first(where: isRunnable) ?? bundled(in: home.appendingPathComponent(bundledRelativeRoot))
    }

    static func isRunnable(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return exists && !isDirectory.boolValue && FileManager.default.isExecutableFile(atPath: url.path)
    }

    /// 目录结构是 `<版本>/claude.app/...` 或 `<版本>/<构建号>/claude.app/...`。
    private static func bundled(in root: URL) -> URL? {
        let versions = children(of: root).sorted {
            $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending
        }
        for version in versions {
            let folders = [version] + children(of: version)
            if let found = folders.map({ $0.appendingPathComponent(bundledBinary) }).first(where: isRunnable) {
                return found
            }
        }
        return nil
    }

    private static func children(of url: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return names.sorted().map { url.appendingPathComponent($0) }
    }
}

/// 通过 `claude -p /usage` 读取官方额度。不读取、不保存登录凭证，也不消耗额度。
public struct ClaudeCLIQuotaProvider: QuotaProvider {
    private static let arguments = [
        "-p", "/usage", "--safe-mode", "--output-format", "json", "--no-session-persistence",
    ]

    private let command: QuotaCommand
    private let timeout: TimeInterval

    /// 创建读取器；`executable` 为 nil 时 ``fetch()`` 抛出「找不到 Claude Code」。
    /// 同时跑几十个任务时读一次要将近两分钟，所以默认最多等 4 分钟。
    public init(executable: URL?, timeout: TimeInterval = 240) {
        command = QuotaCommand(error: .claude, executable: executable, arguments: Self.arguments)
        self.timeout = timeout
    }

    /// 读取一次。失败时抛出 ``UserFacingError``；任务被取消时抛出 `CancellationError`。
    public func fetch() async throws -> QuotaSnapshot {
        let result = try await command.run(timeout: timeout)
        let now = Date()
        return QuotaSnapshot(takenAt: now, windows: try CLIOutput.windows(from: result, now: now))
    }
}
