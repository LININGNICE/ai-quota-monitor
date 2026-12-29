import Contracts
import Foundation

/// 通过 `agy usage` 读取 Gemini 的官方额度。不读取登录凭证，不消耗额度；日志写到空设备，不留文件。
public struct AntigravityQuotaProvider: QuotaProvider {
    private static let arguments = ["--log-file", "/dev/null", "usage", "--json"]

    private let command: QuotaCommand
    private let timeout: TimeInterval

    /// 创建读取器；`executable` 为 nil 时 ``fetch()`` 抛出「找不到 Antigravity」。
    public init(executable: URL?, timeout: TimeInterval = 90) {
        command = QuotaCommand(error: .gemini, executable: executable, arguments: Self.arguments)
        self.timeout = timeout
    }

    /// 读取一次。失败时抛出 ``UserFacingError``；任务被取消时抛出 `CancellationError`。
    public func fetch() async throws -> QuotaSnapshot {
        try AntigravityReply.snapshot(from: try await command.run(timeout: timeout), now: Date())
    }
}

/// 解析 `agy usage --json` 的输出。
enum AntigravityReply {
    private struct Reply: Decodable {
        struct Command: Decodable { var data: Content? }
        struct Content: Decodable { var groups: [Group]? }
        struct Group: Decodable { var buckets: [Bucket]? }
        struct Bucket: Decodable {
            var id: String
            var remaining: Double?
            var resetTime: String?

            enum CodingKeys: String, CodingKey {
                case id
                case remaining = "remaining_fraction"
                case resetTime = "reset_time"
            }
        }

        var command: Command?
    }

    private static let paidOnlyID = "gemini-5h"
    private static let everyPlanID = "gemini-weekly"

    private struct Kind {
        let pool: QuotaWindow.Pool
        let period: String
        let title: String
        let duration: TimeInterval
    }

    /// 键是官方的编号；数组顺序就是界面上的顺序。
    private static let kinds: [(id: String, kind: Kind)] = [
        (paidOnlyID, Kind(pool: .gemini, period: QuotaWindow.sessionID, title: "5 小时 · Gemini 模型", duration: short)),
        (everyPlanID, Kind(pool: .gemini, period: QuotaWindow.weekID, title: "本周 · Gemini 模型", duration: long)),
        ("3p-5h", Kind(pool: third, period: QuotaWindow.sessionID, title: "5 小时 · Claude 和 GPT 模型", duration: short)),
        ("3p-weekly", Kind(pool: third, period: QuotaWindow.weekID, title: "本周 · Claude 和 GPT 模型", duration: long)),
    ]
    private static let third = QuotaWindow.Pool.geminiThirdParty
    private static let short = QuotaWindow.sessionDuration
    private static let long = QuotaWindow.weekDuration
    private static let loginMarkers = ["not logged in", "sign in", "log in", "login", "unauthenticated", "credentials"]

    static func snapshot(from result: CLIResult, now: Date) throws -> QuotaSnapshot {
        guard let start = result.output.firstIndex(of: "{"),
            let reply = try? JSONDecoder().decode(Reply.self, from: Data(result.output[start...].utf8)),
            let groups = reply.command?.data?.groups
        else {
            let message = (result.output + result.errorOutput).lowercased()
            if loginMarkers.contains(where: message.contains) { throw QuotaError.gemini.notLoggedIn }
            throw result.status == 0 ? QuotaError.gemini.unreadable : QuotaError.gemini.failed
        }
        let buckets = Dictionary(groups.flatMap { $0.buckets ?? [] }.map { ($0.id, $0) }) { first, _ in first }
        let windows = kinds.compactMap { id, kind in buckets[id].flatMap { window($0, kind: kind, now: now) } }
        guard !windows.isEmpty else { throw QuotaError.gemini.unreadable }
        // 只有付费套餐（Pro、Ultra）才有 5 小时额度，免费档只有每周额度。按编号判断，不看有没有剩余比例：
        // 5 小时额度用完时，官方可能不给比例，不能当成到期。
        let lacksPaidPlan = buckets[everyPlanID] != nil && buckets[paidOnlyID] == nil
        return QuotaSnapshot(takenAt: now, windows: windows, lacksPaidPlan: lacksPaidPlan)
    }

    private static func window(_ bucket: Reply.Bucket, kind: Kind, now: Date) -> QuotaWindow? {
        guard let remaining = bucket.remaining else { return nil }
        return QuotaWindow(
            id: kind.pool.windowID(kind.period), title: kind.title, usedPercent: (1 - remaining) * 100,
            resetsAt: bucket.resetTime.flatMap { try? Date($0, strategy: .iso8601) }, duration: kind.duration
        ).withoutUnstartedReset(now: now)
    }
}
