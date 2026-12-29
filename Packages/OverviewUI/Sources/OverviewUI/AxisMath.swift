import DesignKit
import Foundation

/// 横轴的一个刻度。
struct TimeTick: Equatable {
    var date: Date
    var label: String
}

/// 图上的一个文字标签位置（中心点）。
struct PlacedLabel: Equatable {
    var x: Double
    var y: Double
    var width: Double
}

/// 刻度与标签摆放。
enum AxisMath {
    private static let hour: TimeInterval = 3_600
    private static let dayLength: TimeInterval = 86_400
    private static let hourlyLimit: TimeInterval = 36 * 3_600
    private static let hourSteps = [1, 2, 3, 4, 6, 12]
    private static let edgeShare = 0.03

    /// 取整点或整天做刻度，靠两端太近的去掉，避免文字被裁掉。
    static func ticks(_ domain: ClosedRange<Date>, maxCount: Int, calendar: Calendar = .current) -> [TimeTick] {
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        let count = max(2, maxCount)
        guard span > 0 else { return [] }
        let margin = span * edgeShare
        let inner = domain.lowerBound.addingTimeInterval(margin)...domain.upperBound.addingTimeInterval(-margin)
        let hourly = span <= hourlyLimit
        let component: Calendar.Component = hourly ? .hour : .day
        let step =
            hourly
            ? hourSteps.first { span / (Double($0) * hour) <= Double(count) } ?? 12
            : max(1, Int((span / dayLength / Double(count)).rounded(.up)))
        var cursor: Date? = calendar.startOfDay(for: domain.lowerBound)
        var result: [TimeTick] = []
        while let date = cursor, date <= inner.upperBound {
            if inner.contains(date) {
                let label =
                    hourly ? Fmt.clock(date, calendar: calendar) : Fmt.day(date, calendar: calendar)
                result.append(TimeTick(date: date, label: label))
            }
            cursor = calendar.date(byAdding: component, value: step, to: date)
        }
        return result
    }

    /// 让水平方向重叠的标签在垂直方向错开；返回顺序与输入一致。
    static func separated(_ labels: [PlacedLabel], gap: Double, bottom: Double) -> [PlacedLabel] {
        var result = labels
        var done: [Int] = []
        for index in labels.indices.sorted(by: { labels[$0].y < labels[$1].y }) {
            for other in done.sorted(by: { result[$0].y < result[$1].y }) {
                let overlapsX = abs(result[index].x - result[other].x) < (result[index].width + result[other].width) / 2
                if overlapsX, abs(result[index].y - result[other].y) < gap {
                    result[index].y = result[other].y + gap
                }
            }
            result[index].y = min(result[index].y, bottom)
            done.append(index)
        }
        return result
    }
}
