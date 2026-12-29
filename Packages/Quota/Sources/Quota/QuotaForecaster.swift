import Contracts
import Foundation

/// 额度松紧的判断阈值（已用百分比）。
enum QuotaThreshold {
    static let exhausted = 100.0
    static let critical = 90.0
    static let tight = 75.0
    static let projectedTight = 95.0
}

/// 预测额度消耗。
public enum QuotaForecaster {
    private static let resetJitter: TimeInterval = 300
    private static let sessionLookback: TimeInterval = 45 * 60
    private static let weekLookback: TimeInterval = 24 * 3_600
    private static let minimumSpan: TimeInterval = 600
    private static let secondsPerHour = 3_600.0

    private struct Point {
        var at: Date
        var percent: Double
    }

    /// 预测窗口走势。
    /// - Parameters:
    ///   - window: 当前窗口。
    ///   - samples: 历史采样，可以包含估算点和上一个周期的点。
    ///   - now: 当前时间。
    ///   - currentPerHour: 按本机记录测出的现在的速度（百分点/小时）；nil 表示只能从采样推算。
    public static func forecast(
        window: QuotaWindow, samples: [QuotaSample], now: Date, currentPerHour: Double? = nil
    ) -> QuotaForecast {
        var forecast = QuotaForecast(
            windowID: window.id, level: level(used: window.usedPercent), percentPerHour: nil,
            projectedPercentAtReset: nil, exhaustsAt: nil, evenPacePercent: nil)
        guard let resetsAt = window.resetsAt, let startsAt = window.startsAt, resetsAt > now else {
            return forecast
        }
        let elapsed = now.timeIntervalSince(startsAt)
        forecast.evenPacePercent = min(100, max(0, elapsed / window.duration * 100))
        guard let rate = currentPerHour ?? rate(window: window, samples: samples, now: now) else { return forecast }
        forecast.percentPerHour = rate
        let projected = window.usedPercent + rate * resetsAt.timeIntervalSince(now) / secondsPerHour
        forecast.projectedPercentAtReset = projected
        let remaining = QuotaThreshold.exhausted - window.usedPercent
        if remaining > 0, projected > QuotaPace.onTimeRange.upperBound {
            forecast.exhaustsAt = now.addingTimeInterval(remaining / rate * secondsPerHour)
        }
        forecast.level = level(used: window.usedPercent, projected: projected, exhaustsAt: forecast.exhaustsAt)
        return forecast
    }

    private static func level(used: Double, projected: Double? = nil, exhaustsAt: Date? = nil) -> QuotaLevel {
        if used >= QuotaThreshold.exhausted { return .exhausted }
        if exhaustsAt != nil { return .critical }
        // 有预测时看撑不撑得到重置；用掉不少但撑得到，不算告急。
        if let projected {
            let isTight = projected >= QuotaThreshold.projectedTight || used >= QuotaThreshold.critical
            return isTight ? .tight : .comfortable
        }
        if used >= QuotaThreshold.critical { return .critical }
        return used >= QuotaThreshold.tight ? .tight : .comfortable
    }

    /// 百分点/小时；窗口刚开始时数据不足，返回 nil。
    private static func rate(window: QuotaWindow, samples: [QuotaSample], now: Date) -> Double? {
        guard let resetsAt = window.resetsAt, let startsAt = window.startsAt,
            now.timeIntervalSince(startsAt) >= minimumSpan
        else { return nil }
        let points =
            samples
            .filter { sample in
                guard sample.windowID == window.id, let reset = sample.resetsAt, sample.at <= now else {
                    return false
                }
                return abs(reset.timeIntervalSince(resetsAt)) <= resetJitter
            }
            .map { Point(at: $0.at, percent: $0.usedPercent) }
            .sorted { $0.at < $1.at }
        let lookback = window.duration <= QuotaWindow.sessionDuration ? sessionLookback : weekLookback
        let recent = recentPoints(points, since: now.addingTimeInterval(-lookback))
        if let first = recent.first, let last = recent.last, recent.count >= 2,
            last.at.timeIntervalSince(first.at) >= minimumSpan
        {
            return max(0, (last.percent - first.percent) / last.at.timeIntervalSince(first.at) * secondsPerHour)
        }
        return max(0, window.usedPercent / now.timeIntervalSince(startsAt) * secondsPerHour)
    }

    /// 历史会压缩水平段，所以要在起点处插值，否则空闲时段会丢失。
    private static func recentPoints(_ points: [Point], since cutoff: Date) -> [Point] {
        let inside = points.filter { $0.at >= cutoff }
        guard let before = points.last(where: { $0.at < cutoff }), let after = inside.first else { return inside }
        let fraction = cutoff.timeIntervalSince(before.at) / after.at.timeIntervalSince(before.at)
        let anchor = Point(at: cutoff, percent: before.percent + (after.percent - before.percent) * fraction)
        return [anchor] + inside
    }
}
