import Contracts
import Foundation

/// 把 `claude -p /usage` 的输出变成额度窗口或错误。
enum CLIOutput {
    private struct Reply: Decodable {
        var result: String?
        var isError: Bool?

        enum CodingKeys: String, CodingKey {
            case result
            case isError = "is_error"
        }
    }

    private static let loginMarkers = [
        "not logged in", "/login", "authentication_error", "invalid api key", "token has expired", "unauthorized",
    ]
    private static let apiKeyMarkers = [
        "subscription plans", "only available for subscri", "total cost:", "api usage billing",
    ]

    /// 解析一次运行结果。
    static func windows(from result: CLIResult, now: Date) throws -> [QuotaWindow] {
        let reply = decode(result.output)
        let succeeded = result.status == 0 && reply?.isError != true
        if succeeded, let text = reply?.result, let windows = try? QuotaTextParser.parse(text, now: now) {
            return windows
        }
        let message = [reply?.result ?? result.output, result.errorOutput].joined(separator: "\n").lowercased()
        if loginMarkers.contains(where: message.contains) { throw QuotaError.claude.notLoggedIn }
        if apiKeyMarkers.contains(where: message.contains) { throw QuotaError.claude.noSubscription }
        throw succeeded || message.contains("unknown option") ? QuotaError.claude.unreadable : QuotaError.claude.failed
    }

    /// 输出前后可能混有提示文字，只取最外层的花括号部分。
    private static func decode(_ output: String) -> Reply? {
        guard let start = output.firstIndex(of: "{"), let end = output.lastIndex(of: "}"), start < end else {
            return nil
        }
        return try? JSONDecoder().decode(Reply.self, from: Data(output[start...end].utf8))
    }
}
