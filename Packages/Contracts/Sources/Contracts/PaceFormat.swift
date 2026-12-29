import Foundation

/// 速度和倍数的写法；卡片、菜单栏和提醒共用，同一个数不会写成两种样子。
public enum PaceFormat {
    private static let maxTimes = 100.0
    private static let minTimes = 0.1

    /// 倍数，例如 `2.6 倍`、`12 倍`。
    public static func times(_ value: Double) -> String {
        if value >= maxTimes { return "\(Int(maxTimes)) 倍以上" }
        if value < minTimes { return "\(minTimes) 倍以下" }
        return value < 9.95 ? String(format: "%.1f 倍", value) : "\(Int(value.rounded())) 倍"
    }

    /// 每小时的百分点，例如 `0.36%`、`3.5%`、`14%`。
    public static func speed(_ percentPerHour: Double) -> String {
        switch percentPerHour {
        case ..<QuotaPace.idlePerHour: "0%"
        case ..<0.995: String(format: "%.2f%%", percentPerHour)
        case ..<9.95: String(format: "%.1f%%", percentPerHour)
        default: "\(Int(percentPerHour.rounded()))%"
        }
    }
}
