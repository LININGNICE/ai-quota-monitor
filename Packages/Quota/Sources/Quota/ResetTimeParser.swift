import Foundation

/// 解析「resets …」后面的时间。
enum ResetTimeParser {
    private static let pattern =
        #"resets\s+(?:at\s+)?(?:(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})"#
        + #"(?:,?\s+(\d{4}))?\s*(?:,|at\b)?\s*)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?(?:\s*\(([^)]+)\))?"#
    private static let months = [
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
    ]
    private static let halfDay = 12
    private static let hoursPerDay = 24
    private static let minutesPerHour = 60

    /// 解析重置时间；没有或看不懂时返回 nil。
    static func parse(_ text: String, now: Date) -> Date? {
        guard let groups = RegexGroups.match(pattern, in: text), let time = time(from: groups) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = groups[7].flatMap(TimeZone.init(identifier:)) ?? .current
        var parts = DateComponents(hour: time.hour, minute: time.minute, second: 0)
        guard let monthName = groups[1]?.lowercased(), let monthIndex = months.firstIndex(of: monthName),
            let day = groups[2].flatMap(Int.init)
        else {
            return calendar.nextDate(after: now, matching: parts, matchingPolicy: .nextTime)
        }
        parts.month = monthIndex + 1
        parts.day = day
        if let year = groups[3].flatMap(Int.init) {
            parts.year = year
            return calendar.date(from: parts)
        }
        return nearest(parts, to: now, calendar: calendar)
    }

    /// 没有年份时，在前后一年里取离现在最近的那个。
    private static func nearest(_ parts: DateComponents, to now: Date, calendar: Calendar) -> Date? {
        let year = calendar.component(.year, from: now)
        let candidates = (year - 1...year + 1).compactMap { candidate -> Date? in
            var dated = parts
            dated.year = candidate
            return calendar.date(from: dated)
        }
        return candidates.min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
    }

    private static func time(from groups: [String?]) -> (hour: Int, minute: Int)? {
        guard var hour = groups[4].flatMap(Int.init) else { return nil }
        let minute = groups[5].flatMap(Int.init)
        if let half = groups[6]?.lowercased() {
            guard (1...halfDay).contains(hour) else { return nil }
            hour = hour % halfDay + (half == "pm" ? halfDay : 0)
        } else if minute == nil {
            // 既没有分钟也没有 am/pm，无法确定是时刻。
            return nil
        }
        guard hour < hoursPerDay, (minute ?? 0) < minutesPerHour else { return nil }
        return (hour, minute ?? 0)
    }
}
