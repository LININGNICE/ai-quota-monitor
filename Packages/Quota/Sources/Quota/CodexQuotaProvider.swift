import Contracts
import Foundation

/// 通过 Codex 自带的 app-server 读取 GPT 的官方额度。不读取登录凭证，不消耗额度，也不会留下会话记录。
public struct CodexQuotaProvider: QuotaProvider {
    private static let requests = [
        #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"ai-quota-monitor","version":"2.0"}}}"#,
        #"{"method":"initialized"}"#,
        #"{"id":\#(CodexReply.requestID),"method":"account/rateLimits/read"}"#,
    ]

    private let command: QuotaCommand
    private let timeout: TimeInterval

    /// 创建读取器；`executable` 为 nil 时 ``fetch()`` 抛出「找不到 Codex」。
    public init(executable: URL?, timeout: TimeInterval = 60) {
        command = QuotaCommand(
            error: .gpt, executable: executable, arguments: ["app-server"],
            input: Self.requests.joined(separator: "\n") + "\n", isComplete: { CodexReply.line(in: $0) != nil })
        self.timeout = timeout
    }

    /// 读取一次。失败时抛出 ``UserFacingError``；任务被取消时抛出 `CancellationError`。
    public func fetch() async throws -> QuotaSnapshot {
        let result = try await command.run(timeout: timeout)
        let now = Date()
        return QuotaSnapshot(takenAt: now, windows: try CodexReply.windows(from: result, now: now))
    }
}

/// 解析 app-server 的回复。
enum CodexReply {
    static let requestID = 2

    private struct Message: Decodable {
        struct Failure: Decodable { var message: String? }
        struct Content: Decodable { var rateLimits: Limits? }
        struct Limits: Decodable {
            var primary: Window?
            var secondary: Window?
        }
        struct Window: Decodable {
            var usedPercent: Double
            var windowDurationMins: Double?
            var resetsAt: Double?
        }

        var id: Int?
        var result: Content?
        var error: Failure?
    }

    /// 额度请求的回复所在的那一行；还没收到时为 nil。
    static func line(in output: String) -> Data? {
        output.split(separator: "\n").map { Data($0.utf8) }.first { decode($0)?.id == requestID }
    }

    static func windows(from result: CLIResult, now: Date) throws -> [QuotaWindow] {
        guard let reply = line(in: result.output).flatMap(decode) else {
            throw isAuthentication(result.errorOutput) ? QuotaError.gpt.notLoggedIn : QuotaError.gpt.failed
        }
        if let failure = reply.error {
            throw isAuthentication(failure.message ?? "") ? QuotaError.gpt.notLoggedIn : QuotaError.gpt.failed
        }
        let limits = [reply.result?.rateLimits?.primary, reply.result?.rateLimits?.secondary]
        let windows = limits.compactMap { limit in
            limit.map {
                CodexWindow.make(
                    usedPercent: $0.usedPercent, minutes: $0.windowDurationMins, resetsAt: $0.resetsAt, now: now)
            }
        }
        guard !windows.isEmpty else { throw QuotaError.gpt.unreadable }
        return windows.sorted { $0.duration < $1.duration }
    }

    private static func decode(_ line: Data) -> Message? { try? JSONDecoder().decode(Message.self, from: line) }

    private static func isAuthentication(_ message: String) -> Bool {
        ["authentication", "not logged in", "login"].contains(where: message.lowercased().contains)
    }
}

/// Codex 的额度窗口。官方只给长度，不给名字；套餐变化时长度也会变。
enum CodexWindow {
    private static let minute: TimeInterval = 60
    private static let hour: TimeInterval = 3_600
    private static let day: TimeInterval = 86_400

    /// 组装一个窗口。
    /// - Parameters:
    ///   - usedPercent: 已用百分比。
    ///   - minutes: 窗口长度；官方没有给出时按一周算。
    ///   - resetsAt: 重置时间（秒）。
    ///   - now: 读取时间。
    static func make(usedPercent: Double, minutes: Double?, resetsAt: Double?, now: Date) -> QuotaWindow {
        let duration = minutes.map { $0 * minute } ?? QuotaWindow.weekDuration
        let title =
            switch duration {
            case QuotaWindow.weekDuration: "本周 · 全部模型"
            case QuotaWindow.sessionDuration: "5 小时窗口"
            case day...: "\(Int((duration / day).rounded())) 天 · 全部模型"
            default: "\(Int((duration / hour).rounded(.up))) 小时窗口"
            }
        return QuotaWindow(
            id: QuotaWindow.Pool.gpt.windowID(duration: duration), title: title, usedPercent: usedPercent,
            resetsAt: resetsAt.map(Date.init(timeIntervalSince1970:)),
            duration: duration
        ).withoutUnstartedReset(now: now)
    }
}

extension QuotaWindow {
    private static let unstartedTolerance: TimeInterval = 120

    /// 窗口从第一次使用才开始计时；没用过时官方给的重置时间总是「现在加上窗口长度」，会一直往后推，所以去掉。
    func withoutUnstartedReset(now: Date) -> QuotaWindow {
        guard usedPercent == 0, let resetsAt,
            abs(resetsAt.timeIntervalSince(now) - duration) <= Self.unstartedTolerance
        else { return self }
        var window = self
        window.resetsAt = nil
        return window
    }
}
