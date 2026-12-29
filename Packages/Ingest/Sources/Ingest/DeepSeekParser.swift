import Contracts
import Foundation

/// DeepSeek 命令行工具的会话统计：整个文件是一个 JSON，只有会话合计，没有每次请求的明细，所以一个会话算一次。
struct DeepSeekParser: LogParser {
    private static let millisecondsPerHour: Int64 = 3_600_000
    private static let hoursPerDay: Int64 = 24
    private static let titleRank = 1

    private(set) var content = ParsedContent()
    private let session: String

    /// `path` 是统计文件的位置，会话编号就是文件名。
    init(path: String) { session = ((path as NSString).lastPathComponent as NSString).deletingPathExtension }

    mutating func consume(_ line: UnsafeRawBufferPointer) {
        guard let record = JSONLine.object(line)?["record"] as? [String: Any],
            let identity = record["identity"] as? [String: Any], let rows = record["rows"] as? [String: Any],
            let totals = Self.value(rows, "tokenUsage")?["totals"] as? [String: Any],
            let time = Self.value(rows, "timeContext")?["lastMessageTime"] as? NSNumber
                ?? identity["createdAt"] as? NSNumber
        else { return }
        let tokens = TokenCounts(
            input: JSONLine.count(totals, "uncachedInputTokens"), output: JSONLine.count(totals, "outputTokens"),
            cacheRead: JSONLine.count(totals, "cacheReadTokens"),
            cacheWrite5m: JSONLine.count(totals, "cacheWriteTokens"))
        guard tokens.total > 0 else { return }
        let used = Self.value(rows, "modelSelection")?["lastUsed"] as? [String: Any]
        content.append(
            ParsedEvent(
                messageID: "deepseek:\(session)", requestID: "", milliseconds: time.int64Value,
                model: (used?["model"] as? String).map(ModelID.canonical) ?? AIVendor.deepseek.rawValue,
                sessionID: session, project: identity["cwd"] as? String ?? "", agentID: "", agentType: nil,
                tokens: tokens, isFast: Self.isPeak(time.int64Value)))
        if let title = (rows["title"] as? [String: Any])?["val"] as? String, !title.isEmpty {
            content.titles.append(ParsedTitle(sessionID: session, title: title, rank: Self.titleRank))
        }
    }

    /// 高峰时段加价：UTC 周一到周五 1–4 点和 6–10 点。中国法定节假日不加价，这里没有排除。
    static func isPeak(_ milliseconds: Int64) -> Bool {
        let hours = milliseconds / millisecondsPerHour
        // 1970 年 1 月 1 日是周四，所以加 3 之后 0 是周一。
        let weekday = (hours / hoursPerDay + 3) % 7
        let hour = hours % hoursPerDay
        return weekday < 5 && ((1..<4).contains(hour) || (6..<10).contains(hour))
    }

    private static func value(_ rows: [String: Any], _ key: String) -> [String: Any]? {
        (rows[key] as? [String: Any])?["val"] as? [String: Any]
    }
}
