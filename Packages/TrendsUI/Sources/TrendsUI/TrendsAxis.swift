import Contracts
import DesignKit
import Foundation

/// 横轴上的一个刻度。
struct AxisTick: Equatable {
    let date: Date
    let label: String
}

/// 坐标刻度的计算。
enum TrendsAxis {
    /// 相邻横轴标签之间至少要留的宽度。
    static let minLabelSpacing: CGFloat = 60
    private static let targetYLines = 4.0
    private static let niceSteps: [Double] = [1, 2, 2.5, 5, 10]
    private static let hourSteps = [1, 2, 3, 4, 6, 12, 24]
    private static let daySteps = [1, 2, 3, 5, 7, 14, 30, 60, 90, 180, 365]

    /// 纵轴刻度：从 0 起的整齐数值，最后一个不小于最大值。`integral` 时步长至少为 1。
    static func valueTicks(maximum: Double, integral: Bool) -> [Double] {
        guard maximum > 0 else { return [0, 1] }
        let raw = maximum / targetYLines
        let magnitude = pow(10, floor(log10(raw)))
        var step = (niceSteps.first { $0 * magnitude >= raw } ?? 10) * magnitude
        if integral { step = max(1, step.rounded(.up)) }
        let count = Int((maximum / step).rounded(.up))
        return (0...max(1, count)).map { Double($0) * step }
    }

    /// 费用的纵轴刻度（美元）：换算成显示的货币以后是整齐的数值。
    static func costTicks(maximum: Double, money: MoneyStyle) -> [Double] {
        valueTicks(maximum: maximum * money.perUSD, integral: false).map { $0 / money.perUSD }
    }

    /// 纵轴文字。
    static func valueLabel(_ value: Double, metric: UsageMetric, money: MoneyStyle) -> String {
        switch metric {
        case .cost: money.price(value)
        case .tokens, .requests: Fmt.compact(value)
        }
    }

    /// 横轴刻度。按天时标签放在当天中间，按小时时放在整点；宽度不够就加大间隔。
    static func timeTicks(starts: [Date], bucket: TimeBucket, width: CGFloat, calendar: Calendar) -> [AxisTick] {
        guard let first = starts.first, let last = starts.last else { return [] }
        let capacity = max(1, Int(width / minLabelSpacing))
        if bucket == .hour || bucket == .tenMinutes {
            return hourTicks(starts: starts, capacity: capacity, calendar: calendar)
        }
        let dayCount =
            (calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: last)
            ).day ?? 0) + 1
        let step = daySteps.first { (dayCount + $0 - 1) / $0 <= capacity } ?? dayCount
        // 从最后一天往前数，保证最近的日期一定有标签。
        return stride(from: (dayCount - 1) % step, to: dayCount, by: step).compactMap { offset in
            let firstDay = calendar.startOfDay(for: first)
            guard let day = calendar.date(byAdding: .day, value: offset, to: firstDay) else { return nil }
            let halfDay = TimeBucket.day.seconds / 2
            return AxisTick(date: day.addingTimeInterval(halfDay), label: Fmt.day(day, calendar: calendar))
        }
    }

    private static func hourTicks(starts: [Date], capacity: Int, calendar: Calendar) -> [AxisTick] {
        for step in hourSteps {
            let picked = starts.filter {
                let parts = calendar.dateComponents([.hour, .minute], from: $0)
                return (parts.minute ?? 0) == 0 && (parts.hour ?? 0) % step == 0
            }
            if picked.count <= capacity || step == hourSteps.last {
                return picked.map { AxisTick(date: $0, label: hourLabel($0, calendar: calendar)) }
            }
        }
        return []
    }

    private static func hourLabel(_ date: Date, calendar: Calendar) -> String {
        calendar.component(.hour, from: date) == 0
            ? Fmt.day(date, calendar: calendar) : Fmt.clock(date, calendar: calendar)
    }
}
