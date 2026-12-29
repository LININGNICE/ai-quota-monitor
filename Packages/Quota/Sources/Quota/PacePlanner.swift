import Contracts
import Foundation

/// 测算重置前能不能用完。全部是纯计算；费用来自本机记录，再按官方百分比折算成百分点。
public enum PacePlanner {
    private static let hour: TimeInterval = 3_600
    /// 距重置多久以内，用最近多久的平均速度：越临近重置，越看重刚刚的速度。
    private static let lookbacks: [(timeLeft: TimeInterval, lookback: TimeInterval)] = [
        (8 * hour, hour / 4), (24 * hour, 3 * hour),
    ]
    private static let longLookback: TimeInterval = 24 * hour
    /// 5 小时窗口本来就短，一阵忙闲影响很大，固定看最近 1 小时。
    private static let sessionLookback: TimeInterval = hour
    private static let resetJitter: TimeInterval = 300
    private static let full = 100.0
    /// 官方百分比是整数，用得太少时折算误差很大。
    private static let minimumPercent = 3.0
    private static let reliablePercent = 10.0
    /// 样本太少的模型不给出单个任务的速度（小时）。
    private static let minimumTaskHours = 3.0

    /// 折算依据：从周期开始到某次读数，用掉了多少百分点。
    public struct Calibration: Hashable, Sendable {
        /// 周期开始到读数的时间段。
        public var interval: DateInterval
        /// 读数的百分比。
        public var percent: Double
    }

    /// 过去费用最高的一段。
    public struct Peak: Hashable, Sendable {
        /// 平均每小时费用（美元）。
        public var costPerHour: Double
        /// 起点。
        public var start: Date
        /// 长度（秒）。
        public var duration: TimeInterval
    }

    /// 计算「现在的速度」时往前看多久（秒）。
    /// - Parameters:
    ///   - window: 额度窗口。
    ///   - timeLeft: 距重置还有多久（秒）。
    public static func lookback(for window: QuotaWindow, timeLeft: TimeInterval) -> TimeInterval {
        if window.duration <= QuotaWindow.sessionDuration { return sessionLookback }
        return lookbacks.first { timeLeft <= $0.timeLeft }?.lookback ?? longLookback
    }

    /// 选出最可靠的折算依据：本周期用得够多就用本周期，否则用历史上用得最多的周期。
    /// - Parameters:
    ///   - window: 当前窗口。
    ///   - takenAt: 当前读数的时间。
    ///   - samples: 该窗口的历史采样，按时间升序；估算点会被忽略。
    public static func calibration(window: QuotaWindow, takenAt: Date, samples: [QuotaSample]) -> Calibration? {
        var candidates: [Calibration] = []
        if let start = window.startsAt, takenAt > start {
            let current = Calibration(
                interval: DateInterval(start: start, end: takenAt), percent: min(full, window.usedPercent))
            if current.percent >= reliablePercent { return current }
            candidates.append(current)
        }
        for period in periods(samples) where !isSamePeriod(period.first?.resetsAt, window.resetsAt) {
            // 到顶之后百分比不再增加，所以取第一次到顶的读数。
            guard let sample = period.first(where: { $0.usedPercent >= full }) ?? period.last,
                let start = sample.resetsAt?.addingTimeInterval(-window.duration), sample.at > start
            else { continue }
            candidates.append(
                Calibration(
                    interval: DateInterval(start: start, end: sample.at), percent: min(full, sample.usedPercent)))
        }
        guard let best = candidates.max(by: { $0.percent < $1.percent }), best.percent >= minimumPercent else {
            return nil
        }
        return best
    }

    /// 在每小时用量里找出费用最高的连续一段；历史比这段时间还短时返回 nil。
    /// - Parameters:
    ///   - hourly: 按小时汇总的用量，任意模型。
    ///   - window: 只统计这个窗口包含的模型。
    ///   - duration: 这段时间的长度（秒）。
    public static func peak(hourly: [UsagePoint], window: QuotaWindow, duration: TimeInterval) -> Peak? {
        guard let origin = hourly.map(\.start).min(), let latest = hourly.map(\.start).max() else { return nil }
        let index = { (date: Date) in Int((date.timeIntervalSince(origin) / hour).rounded()) }
        let length = max(1, Int((duration / hour).rounded()))
        guard index(latest) + 1 >= length else { return nil }
        var costs = [Double](repeating: 0, count: index(latest) + 1)
        for point in hourly where window.covers(point.model) {
            costs[index(point.start)] += point.costUSD
        }
        var sum = 0.0
        var best = (cost: 0.0, start: 0)
        for (position, cost) in costs.enumerated() {
            sum += cost
            if position >= length { sum -= costs[position - length] }
            if position + 1 >= length, sum > best.cost { best = (sum, position + 1 - length) }
        }
        guard best.cost > 0 else { return nil }
        return Peak(
            costPerHour: best.cost / Double(length), start: origin.addingTimeInterval(Double(best.start) * hour),
            duration: Double(length) * hour)
    }

    /// 各模型单个任务持续工作一小时的平均费用（美元）；两份数据须是同一时间段、同一粒度。
    public static func taskCosts(
        points: [UsagePoint], concurrency: [ConcurrencyPoint], bucket: TimeBucket
    ) -> [String: Double] {
        var hours: [String: Double] = [:]
        for point in concurrency { hours[point.model, default: 0] += Double(point.agents) * bucket.seconds / hour }
        var costs: [String: Double] = [:]
        for point in points { costs[point.model, default: 0] += point.costUSD }
        return costs.reduce(into: [:]) { result, item in
            guard let worked = hours[item.key], worked >= minimumTaskHours, item.value > 0 else { return }
            result[item.key] = item.value / worked
        }
    }

    /// 同一份额度里统计全部模型的其他窗口，在本窗口重置前最多还允许用掉多少；取最紧的一个。
    /// - Parameters:
    ///   - window: 本窗口。
    ///   - windows: 全部窗口。
    ///   - costPerPercent: 各窗口每个百分点的费用，键是窗口标识。
    ///   - now: 当前时间。
    public static func limit(
        for window: QuotaWindow, windows: [QuotaWindow], costPerPercent: [String: Double], now: Date
    ) -> PaceLimit? {
        guard let end = window.resetsAt, let ownCost = costPerPercent[window.id], ownCost > 0 else { return nil }
        let limits = windows.compactMap { other -> PaceLimit? in
            guard other.id != window.id, other.pool == window.pool, other.family == nil,
                let cost = costPerPercent[other.id]
            else { return nil }
            // 还没开始的窗口，从现在起就有完整额度。
            let next = other.resetsAt.map { max($0, now) } ?? now
            let remaining = next > now ? other.remainingPercent : 0
            let renewals = max(0, (end.timeIntervalSince(next) / other.duration).rounded(.up))
            let percent = (remaining + renewals * full) * cost / ownCost
            return PaceLimit(windowID: other.id, title: other.title, percent: percent)
        }
        return limits.min { $0.percent < $1.percent }
    }

    /// 估算以往各周期的走势：官方不提供历史，所以按固定周期往回推，并假设每个百分点的费用没有变。
    /// 5 小时窗口从第一次使用才开始计时，GPT 和 Gemini 的每周额度也一样，还可能提前重置，都推不准，
    /// 所以只支持 Claude 按周重置的窗口；只估算有完整记录的周期。
    /// - Parameters:
    ///   - window: 当前窗口。
    ///   - hourly: 按小时汇总的用量，任意模型。
    ///   - costPerPercent: 每个百分点的费用。
    ///   - readings: 该窗口的官方读数，按时间升序；从周期内第一次读数起不再估算。
    public static func pastCycles(
        window: QuotaWindow, hourly: [UsagePoint], costPerPercent: Double, readings: [QuotaSample]
    ) -> [QuotaSample] {
        guard window.vendor == .claude, window.duration >= QuotaWindow.weekDuration, costPerPercent > 0,
            var end = window.startsAt,
            let earliest = hourly.map(\.start).min()
        else { return [] }
        let own = hourly.filter { window.covers($0.model) }
        var cycles: [[QuotaSample]] = []
        while end.addingTimeInterval(-window.duration) >= earliest {
            let start = end.addingTimeInterval(-window.duration)
            let known = readings.first { $0.at >= start && $0.at < end }
            let stop = known?.at ?? end
            let points = own.filter { $0.start >= start && $0.start < stop }
            let cost = points.reduce(0) { $0 + $1.costUSD }
            var cycle = window
            cycle.resetsAt = end
            cycle.usedPercent = known?.usedPercent ?? min(full, cost / costPerPercent)
            var samples = QuotaEstimator.estimate(window: cycle, takenAt: stop, points: points)
            if known == nil {
                // 停用之后百分比不变，画到重置前一刻；完全没用过时就是一条零线。
                if samples.isEmpty { samples = [estimated(cycle, at: start)] }
                samples.append(estimated(cycle, at: end.addingTimeInterval(-1)))
            }
            cycles.append(samples)
            end = start
        }
        return cycles.reversed().flatMap { $0 }
    }

    private static func estimated(_ window: QuotaWindow, at date: Date) -> QuotaSample {
        QuotaSample(
            windowID: window.id, at: date, usedPercent: window.usedPercent, resetsAt: window.resetsAt,
            source: .estimated)
    }

    private static func periods(_ samples: [QuotaSample]) -> [[QuotaSample]] {
        samples.filter { $0.source == .official && $0.resetsAt != nil }.reduce(into: []) { result, sample in
            if isSamePeriod(result.last?.last?.resetsAt, sample.resetsAt) {
                result[result.count - 1].append(sample)
            } else {
                result.append([sample])
            }
        }
    }

    private static func isSamePeriod(_ left: Date?, _ right: Date?) -> Bool {
        guard let left, let right else { return false }
        return abs(left.timeIntervalSince(right)) <= resetJitter
    }
}
