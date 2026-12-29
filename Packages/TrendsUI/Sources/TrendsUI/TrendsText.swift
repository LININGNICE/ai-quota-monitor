import Contracts
import DesignKit
import Foundation

/// 页面上的文案与取值规则。
enum TrendsText {
    private static let weekdayNames = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    private static let hoursPerDay = 24

    /// 按度量写数值。
    static func value(_ value: Double, metric: UsageMetric, money: MoneyStyle) -> String {
        switch metric {
        case .cost: money.text(value)
        case .tokens: Fmt.compact(value)
        case .requests: Fmt.count(Int(value.rounded()))
        }
    }

    /// 合计里指定度量的数值。
    static func amount(_ totals: UsageTotals, metric: UsageMetric) -> Double {
        switch metric {
        case .cost: totals.costUSD
        case .tokens: Double(totals.tokens.total)
        case .requests: Double(totals.requests)
        }
    }

    /// 上一个同长时间段的叫法。
    static func previousName(_ range: UsageRange) -> String {
        switch range {
        case .today: "前一时段"
        case .last24Hours: "前 24 小时"
        case .last7Days: "前 7 天"
        case .last30Days: "前 30 天"
        case .all: "上一时段"
        }
    }

    /// 同比说明，例如「比前 7 天少 15%」；没有可比数据时返回 nil。
    static func comparison(current: Double, previous: Double?, range: UsageRange) -> String? {
        guard let previous, previous > 0 else { return nil }
        let percent = Int(((current - previous) / previous * 100).rounded())
        let name = previousName(range)
        if percent == 0 { return "与\(name)持平" }
        return "比\(name)\(percent > 0 ? "多" : "少") \(Fmt.count(abs(percent)))%"
    }

    /// 缓存命中率的同比说明，按百分点比较。
    static func hitRateComparison(current: Double?, previous: Double?, range: UsageRange) -> String? {
        guard let current, let previous, previous > 0 else { return nil }
        let points = Int(((current - previous) * 100).rounded())
        let name = previousName(range)
        if points == 0 { return "与\(name)持平" }
        return "比\(name)\(points > 0 ? "高" : "低") \(abs(points)) 个百分点"
    }

    /// 缓存节省占「不用缓存时的费用」的比例说明；没有节省时返回 nil。
    static func savingsNote(_ totals: UsageTotals) -> String? {
        guard totals.cacheSavingsUSD > 0 else { return nil }
        let share = totals.cacheSavingsUSD / (totals.cacheSavingsUSD + totals.costUSD)
        return "比不用缓存省 \(Fmt.share(share))"
    }

    /// 主图标题。
    static func chartTitle(_ bucket: TimeBucket) -> String {
        switch bucket {
        case .tenMinutes: "每 10 分钟用量"
        case .hour: "每小时用量"
        case .sixHours: "每 6 小时用量"
        case .day: "每天用量"
        }
    }

    /// 时间段的写法，例如 `12月26日 06:00–12:00`。
    static func period(_ start: Date, bucket: TimeBucket, calendar: Calendar, showsWeekday: Bool = true) -> String {
        let date = Fmt.day(start, calendar: calendar)
        let day = showsWeekday ? "\(date) \(Fmt.weekday(start, calendar: calendar))" : date
        guard bucket != .day else { return day }
        let end = ChartData.next(after: start, bucket: bucket, calendar: calendar)
        let endText = calendar.isDate(end, inSameDayAs: start) ? Fmt.clock(end, calendar: calendar) : "24:00"
        return "\(day) \(Fmt.clock(start, calendar: calendar))–\(endText)"
    }

    /// 星期名称：1 为周一。
    static func weekday(_ number: Int) -> String {
        weekdayNames.indices.contains(number - 1) ? weekdayNames[number - 1] : ""
    }

    /// 热力图格子说明，例如 `周三 14:00–15:00 · $12.30`。
    static func heatCell(
        weekday number: Int, hour: Int, value amount: Double, metric: UsageMetric, money: MoneyStyle
    ) -> String {
        let range = String(format: "%02d:00–%02d:00", hour, (hour + 1) % hoursPerDay == 0 ? hoursPerDay : hour + 1)
        let unit = metric == .requests ? " 次请求" : metric == .tokens ? " Token" : ""
        return "\(weekday(number)) \(range) · \(value(amount, metric: metric, money: money))\(unit)"
    }

    /// 用量最多的时段；全部为 0 时返回 nil，并列时取较早的。
    static func busiest(_ cells: [HeatCell], metric: UsageMetric) -> HeatCell? {
        cells.sorted { ($0.weekday, $0.hour) < ($1.weekday, $1.hour) }
            .reduce(nil) { best, cell in
                let current = amount(cell.totals, metric: metric)
                let record = best.map { amount($0.totals, metric: metric) } ?? 0
                return current > record ? cell : best
            }
    }

    /// 最忙时段的一句话。
    static func busiestSentence(_ cell: HeatCell) -> String {
        "最常用的时段是\(weekday(cell.weekday)) \(String(format: "%02d:00", cell.hour))"
    }

    /// 热力图颜色深浅（0 表示没有用量）。
    static func heatOpacity(value: Double, maximum: Double) -> Double {
        let lightest = 0.16
        guard value > 0, maximum > 0 else { return 0 }
        return lightest + (1 - lightest) * min(1, value / maximum)
    }
}

/// 模型筛选的切换规则；nil 表示全部。
enum ModelFilter {
    static func toggle(_ model: String, selected: Set<String>?, available: [String]) -> Set<String>? {
        var next = selected ?? []
        if next.contains(model) {
            next.remove(model)
        } else {
            next.insert(model)
        }
        if next.isEmpty || (!available.isEmpty && next.isSuperset(of: available)) { return nil }
        return next
    }
}

/// 排行中的一行及其占比。
struct RankedRow: Identifiable, Equatable {
    let row: BreakdownRow
    let value: Double
    /// 占当前范围合计的比例（0...1）。
    let share: Double
    /// 条形长度相对第一名的比例（0...1）。
    let barFraction: Double

    var id: String { row.id }
}

/// 排行计算。
enum Ranking {
    static let maxRows = 10

    /// 按度量从高到低取前几行。`total` 为 0 时用各行之和作分母。
    static func rows(_ rows: [BreakdownRow], metric: UsageMetric, total: Double) -> [RankedRow] {
        let valued = rows.map { ($0, TrendsText.amount($0.totals, metric: metric)) }
            .sorted { ($1.1, $0.0.id) < ($0.1, $1.0.id) }
        let sum = total > 0 ? total : valued.reduce(0) { $0 + $1.1 }
        let top = valued.first?.1 ?? 0
        return valued.prefix(maxRows).map { row, value in
            RankedRow(
                row: row, value: value, share: sum > 0 ? min(1, value / sum) : 0,
                barFraction: top > 0 ? value / top : 0)
        }
    }
}
