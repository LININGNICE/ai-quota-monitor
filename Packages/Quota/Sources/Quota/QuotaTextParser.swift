import Contracts
import Foundation

/// 解析 Claude Code `/usage` 的文字输出。
public enum QuotaTextParser {
    private static let sectionEnd = "what's contributing"
    private static let allModels = "all models"
    private static let linePattern =
        #"^Current (session|week \((.+?)\))\s*:\s*<?\s*(\d+(?:\.\d+)?)\s*%\s*used(.*)$"#

    /// 解析全部额度窗口；一个都找不到时抛出 ``UserFacingError``。
    public static func parse(_ text: String, now: Date) throws -> [QuotaWindow] {
        var windows: [QuotaWindow] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // 之后是本机统计说明，里面的百分比不是额度。
            if trimmed.lowercased().hasPrefix(sectionEnd) { break }
            guard let window = window(from: trimmed, now: now) else { continue }
            if !windows.contains(where: { $0.id == window.id }) { windows.append(window) }
        }
        guard !windows.isEmpty else { throw QuotaError.claude.unreadable }
        return windows
    }

    private static func window(from line: String, now: Date) -> QuotaWindow? {
        guard let groups = RegexGroups.match(linePattern, in: line), let percent = groups[3].flatMap(Double.init)
        else { return nil }
        let resetsAt = ResetTimeParser.parse(groups[4] ?? "", now: now)
        guard let name = groups[2]?.trimmingCharacters(in: .whitespaces) else {
            return QuotaWindow(
                id: QuotaWindow.sessionID, title: "5 小时窗口", usedPercent: percent, resetsAt: resetsAt,
                duration: QuotaWindow.sessionDuration)
        }
        if name.lowercased() == allModels {
            return QuotaWindow(
                id: QuotaWindow.weekID, title: "本周 · 全部模型", usedPercent: percent, resetsAt: resetsAt,
                duration: QuotaWindow.weekDuration)
        }
        return QuotaWindow(
            id: "\(QuotaWindow.weekID):\(name.lowercased())", title: "本周 · \(name)", usedPercent: percent,
            resetsAt: resetsAt, duration: QuotaWindow.weekDuration, family: ModelID.family(name))
    }
}
