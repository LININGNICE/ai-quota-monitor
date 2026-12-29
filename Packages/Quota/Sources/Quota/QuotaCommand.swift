import Contracts
import Foundation

/// 运行一家的命令行工具读取额度：检查位置、准备环境、把失败换成可以展示的错误。
struct QuotaCommand: Sendable {
    private static let inheritedKeys = ["HOME", "USER", "LOGNAME", "PATH", "SHELL", "TMPDIR"]
    private static let language = "en_US.UTF-8"
    private static let defaultPath = "/usr/bin:/bin:/usr/sbin:/sbin"

    let error: QuotaError
    let executable: URL?
    let arguments: [String]
    /// 启动后写入标准输入的内容；写完不关闭，直到命令结束。
    var input: String?
    /// 输出满足条件时就结束命令；nil 表示等它自己退出。
    var isComplete: (@Sendable (String) -> Bool)?

    /// 运行一次。失败时抛出 ``UserFacingError``；任务被取消时抛出 `CancellationError`。
    func run(timeout: TimeInterval) async throws -> CLIResult {
        guard let executable, FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw error.notFound
        }
        let process = CLIProcess(
            executable: executable, arguments: arguments,
            environment: Self.environment(executable: executable, from: ProcessInfo.processInfo.environment),
            directory: FileManager.default.temporaryDirectory, input: input, isComplete: isComplete)
        do {
            return try await process.run(timeout: timeout)
        } catch let failure as CLIFailure {
            throw failure == .timedOut ? error.timedOut : error.launchFailed
        }
    }

    /// 只保留必要的环境变量，避免把当前会话的配置和密钥带进子进程。
    static func environment(executable: URL, from source: [String: String]) -> [String: String] {
        var environment = source.filter { inheritedKeys.contains($0.key) }
        environment["HOME"] = environment["HOME"] ?? NSHomeDirectory()
        environment["USER"] = environment["USER"] ?? NSUserName()
        // 脚本形式安装的命令需要在同一目录里找到解释器。
        let directory = executable.deletingLastPathComponent().path
        environment["PATH"] = "\(environment["PATH"] ?? defaultPath):\(directory)"
        environment["LANG"] = language
        return environment
    }
}
