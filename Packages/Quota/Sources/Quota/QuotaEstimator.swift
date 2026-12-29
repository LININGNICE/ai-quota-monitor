import Contracts
import Foundation

/// 用本机记录推算当前窗口中、第一次官方读数之前的走势。
public enum QuotaEstimator {
    /// 按费用比例把 `window.usedPercent` 摊回到窗口开始以来的各时间段，结果全部标记为估算。
    /// - Parameters:
    ///   - window: 官方读数。
    ///   - takenAt: 官方读数的时间。
    ///   - points: 窗口开始到 `takenAt` 的本机用量，任意模型；函数内部只取这个窗口统计的模型。
    public static func estimate(window: QuotaWindow, takenAt: Date, points: [UsagePoint]) -> [QuotaSample] {
        guard let startsAt = window.startsAt, window.usedPercent > 0, takenAt > startsAt else { return [] }
        let length = bucketLength(points)
        var costs: [Date: Double] = [:]
        for point in points where point.start < takenAt && point.start.addingTimeInterval(length) > startsAt {
            guard window.covers(point.model) else { continue }
            costs[min(point.start.addingTimeInterval(length), takenAt), default: 0] += max(0, point.costUSD)
        }
        let total = costs.values.reduce(0, +)
        guard total > 0 else { return [] }
        var spent = 0.0
        var samples = [sample(window, at: startsAt, percent: 0)]
        for (end, cost) in costs.sorted(by: { $0.key < $1.key }) {
            spent += cost
            samples.append(sample(window, at: end, percent: window.usedPercent * min(1, spent / total)))
        }
        return samples
    }

    /// 用量点不带粒度：取所有起点都对齐、且不大于最小间隔的最粗粒度。
    private static func bucketLength(_ points: [UsagePoint]) -> TimeInterval {
        let starts = Set(points.map(\.start)).sorted()
        let gap = zip(starts.dropFirst(), starts).map { $0.timeIntervalSince($1) }.min() ?? .infinity
        let fitting = TimeBucket.allCases.last { bucket in
            bucket.seconds <= gap && starts.allSatisfy { bucket.start(of: $0) == $0 }
        }
        return (fitting ?? .tenMinutes).seconds
    }

    private static func sample(_ window: QuotaWindow, at: Date, percent: Double) -> QuotaSample {
        QuotaSample(windowID: window.id, at: at, usedPercent: percent, resetsAt: window.resetsAt, source: .estimated)
    }
}
