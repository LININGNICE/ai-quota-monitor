import Darwin
import Foundation

/// 解析记录里的 UTC 时间，例如 `2026-12-26T00:53:45.123Z`。
enum Timestamp {
    private static let millisecondsPerSecond: Int64 = 1_000
    private static let fractionScale = 100
    private static let baseYear: Int32 = 1_900
    /// 秒之前各字段之间的分隔符个数与顺序：年-月-日T时:分:秒。
    private static let fieldCount = 6

    /// 返回毫秒时间戳；格式不符时返回 nil。只接受以 `Z` 结尾的 UTC 时间。
    static func milliseconds(_ text: String) -> Int64? {
        guard text.hasSuffix("Z") else { return nil }
        let parts = text.dropLast().split(whereSeparator: { "-T:.".contains($0) })
        let numbers = parts.prefix(fieldCount).compactMap { Int32($0) }
        guard numbers.count == fieldCount else { return nil }
        var time = tm()
        time.tm_year = numbers[0] - baseYear
        time.tm_mon = numbers[1] - 1
        time.tm_mday = numbers[2]
        time.tm_hour = numbers[3]
        time.tm_min = numbers[4]
        time.tm_sec = numbers[5]
        var fraction: Int64 = 0
        if parts.count > fieldCount {
            var scale = fractionScale
            for digit in parts[fieldCount] {
                fraction += Int64((digit.wholeNumberValue ?? 0) * scale)
                scale /= 10
            }
        }
        return Int64(timegm(&time)) * millisecondsPerSecond + fraction
    }

    /// 时间转毫秒，向上取整，用于左闭右开的边界；超出范围时收敛到极值。
    static func boundary(_ date: Date) -> Int64 {
        let value = (date.timeIntervalSince1970 * Double(millisecondsPerSecond)).rounded(.up)
        return Int64(exactly: value) ?? (value < 0 ? .min : .max)
    }

    /// 毫秒时间戳转时间。
    static func date(_ milliseconds: Int64) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds) / Double(millisecondsPerSecond))
    }
}
