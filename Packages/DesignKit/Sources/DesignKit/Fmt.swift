import Foundation

/// 数字与时间的统一写法。
public enum Fmt {
    private static let wan = 10_000.0
    private static let yi = 100_000_000.0

    /// 百分比，例如 `77%`。
    public static func percent(_ value: Double) -> String { "\(Int(value.rounded()))%" }

    /// 占比（0...1），例如 `46%`；大于 0 但不足 1% 时写 `<1%`。
    public static func share(_ value: Double) -> String { value > 0 && value < 0.01 ? "<1%" : percent(value * 100) }

    /// token 等大数，例如 `9,284`、`12.9 万`、`3.42 亿`。
    public static func compact(_ value: Double) -> String {
        switch abs(value) {
        case ..<wan: count(Int(value.rounded()))
        case ..<yi: "\(trimmed(value / wan, abs(value) < 100 * wan ? 1 : 0)) 万"
        default: "\(trimmed(value / yi, 2)) 亿"
        }
    }

    /// 带千分位的整数。
    public static func count(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic).locale(numberLocale))
    }

    /// 带千分位、固定小数位数的数字。
    static func decimal(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).grouping(.automatic).locale(numberLocale))
    }

    /// 时长，例如 `25 分钟`、`7 小时 5 分`、`2 天 3 小时`。
    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds / 60).rounded(.down)))
        let (days, hours, rest) = (minutes / 1_440, minutes % 1_440 / 60, minutes % 60)
        if days > 0 { return hours > 0 ? "\(days) 天 \(hours) 小时" : "\(days) 天" }
        if hours > 0 { return rest > 0 ? "\(hours) 小时 \(rest) 分" : "\(hours) 小时" }
        return minutes == 0 ? "不到 1 分钟" : "\(minutes) 分钟"
    }

    /// 只留最大单位的倒计时，用在菜单栏，例如 `2 天`、`6 小时`、`25 分钟`。
    public static func countdown(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.down))
        if minutes >= 2_880 { return "\(minutes / 1_440) 天" }
        if minutes >= 60 { return "\(minutes / 60) 小时" }
        return minutes > 0 ? "\(minutes) 分钟" : "即将重置"
    }

    /// 时刻，例如 `今天 17:00`、`明天 09:00`、`周六 17:00`、`12月20日 17:00`。
    public static func moment(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days =
            calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day
            ?? 0
        let time = clock(date, calendar: calendar)
        switch days {
        case 0: return "今天 \(time)"
        case 1: return "明天 \(time)"
        case -1: return "昨天 \(time)"
        case 2...6: return "\(weekday(date, calendar: calendar)) \(time)"
        default: return "\(day(date, calendar: calendar)) \(time)"
        }
    }

    /// 几点几分，例如 `17:00`。
    public static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// 日期，例如 `12月26日`。
    public static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)月\(parts.day ?? 0)日"
    }

    /// 星期，例如 `周六`。
    public static func weekday(_ date: Date, calendar: Calendar = .current) -> String {
        ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][calendar.component(.weekday, from: date) - 1]
    }

    /// 距今多久，例如 `刚刚`、`3 分钟前`。
    public static func ago(_ date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        return seconds < 60 ? "刚刚" : "\(duration(seconds))前"
    }

    /// 项目目录的显示名：取最后一级目录；用户主目录显示「主目录」。
    public static func project(_ path: String) -> String {
        path == NSHomeDirectory() ? "主目录" : (path as NSString).lastPathComponent
    }

    private static let numberLocale = Locale(identifier: "en_US")

    private static func trimmed(_ value: Double, _ digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)).grouping(.automatic).locale(numberLocale))
    }
}
