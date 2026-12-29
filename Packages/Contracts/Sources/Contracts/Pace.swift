import Foundation

/// 过去最快的一段时间，用来判断需要的速度是否现实。
public struct PaceRecord: Hashable, Codable, Sendable {
    /// 平均每小时用掉的百分点。
    public var percentPerHour: Double
    /// 这段时间的起点。
    public var start: Date
    /// 这段时间的长度（秒）。
    public var duration: TimeInterval

    /// 逐项创建。
    public init(percentPerHour: Double, start: Date, duration: TimeInterval) {
        self.percentPerHour = percentPerHour
        self.start = start
        self.duration = duration
    }
}

/// 同时受到的另一个额度窗口的限制。
public struct PaceLimit: Hashable, Codable, Sendable {
    /// 那个窗口的标识。
    public var windowID: String
    /// 那个窗口的名称。
    public var title: String
    /// 受它限制，重置前最多还能用掉多少百分点（按本窗口计）。
    public var percent: Double

    /// 逐项创建。
    public init(windowID: String, title: String, percent: Double) {
        self.windowID = windowID
        self.title = title
        self.percent = percent
    }
}

/// 一个任务持续工作时的消耗速度。
public struct TaskSpeed: Hashable, Codable, Sendable, Identifiable {
    /// 模型编号。
    public var model: String
    /// 每小时用掉的百分点。
    public var percentPerHour: Double
    /// 标识。
    public var id: String { model }

    /// 逐项创建。
    public init(model: String, percentPerHour: Double) {
        self.model = model
        self.percentPerHour = percentPerHour
    }
}

/// 「重置前能不能用完」的测算；百分点都按本窗口计。
public struct QuotaPace: Hashable, Codable, Sendable {
    /// 结论。
    public enum Verdict: String, Codable, Sendable {
        /// 会提前用完。
        case early
        /// 重置前差不多刚好用完。
        case onTime
        /// 会剩下，加快后来得及用完。
        case reachable
        /// 会剩下，而且需要的速度超过以往最快，或会先被别的窗口卡住。
        case hard
        /// 会剩下，还没有历史可以比较。
        case unknown
    }

    /// 重置时的已用百分比落在这个范围内，就算刚好用完。
    public static let onTimeRange = 97.0...103.0
    /// 低于这个速度（百分点/小时）时显示为 0%，按没有在用处理。
    public static let idlePerHour = 0.005
    private static let full = 100.0
    private static let secondsPerHour = 3_600.0

    /// 窗口标识。
    public var windowID: String
    /// 已用百分比。
    public var usedPercent: Double
    /// 测算时间。
    public var measuredAt: Date
    /// 重置时间。
    public var resetsAt: Date
    /// 现在的速度（百分点/小时）。
    public var currentPerHour: Double
    /// 现在的速度是最近多久的平均（秒）。
    public var lookback: TimeInterval
    /// 每个百分点约合多少美元（按 API 价格折算）。
    public var costPerPercent: Double
    /// 过去同样长时间里最快的一段；历史不够长时为 nil。
    public var record: PaceRecord?
    /// 其他窗口的限制；无法估计时为 nil。
    public var limit: PaceLimit?
    /// 各模型单个任务的速度，从快到慢。
    public var taskSpeeds: [TaskSpeed]

    /// 逐项创建。
    public init(
        windowID: String, usedPercent: Double, measuredAt: Date, resetsAt: Date, currentPerHour: Double,
        lookback: TimeInterval, costPerPercent: Double, record: PaceRecord? = nil, limit: PaceLimit? = nil,
        taskSpeeds: [TaskSpeed] = []
    ) {
        self.windowID = windowID
        self.usedPercent = usedPercent
        self.measuredAt = measuredAt
        self.resetsAt = resetsAt
        self.currentPerHour = currentPerHour
        self.lookback = lookback
        self.costPerPercent = costPerPercent
        self.record = record
        self.limit = limit
        self.taskSpeeds = taskSpeeds
    }

    /// 距重置多少小时。
    public var hoursLeft: Double { max(0, resetsAt.timeIntervalSince(measuredAt)) / Self.secondsPerHour }
    /// 还剩多少百分点。
    public var remainingPercent: Double { max(0, Self.full - usedPercent) }
    /// 刚好在重置时用完需要的速度（百分点/小时）。
    public var neededPerHour: Double { hoursLeft > 0 ? remainingPercent / hoursLeft : 0 }
    /// 现在是否没有在用。
    public var isIdle: Bool { currentPerHour < Self.idlePerHour }
    /// 需要的速度是现在的几倍；现在没有在用时为 nil。
    public var multiplier: Double? { isIdle ? nil : neededPerHour / currentPerHour }
    /// 照现在的速度，重置时的已用百分比；可能超过 100。会先被其他窗口卡住时，只算到卡住的位置。
    public var projectedPercent: Double {
        let gain = currentPerHour * hoursLeft
        guard isBlockedByLimit, let limit else { return usedPercent + gain }
        return usedPercent + min(gain, limit.percent)
    }
    /// 到重置为止的平均速度（百分点/小时）：通常就是现在的速度，会先被其他窗口卡住时更慢。
    public var expectedPerHour: Double {
        hoursLeft > 0 ? (projectedPercent - usedPercent) / hoursLeft : currentPerHour
    }
    /// 照现在的速度，重置时会剩下多少百分点。
    public var leftoverPercent: Double { max(0, Self.full - projectedPercent) }

    /// 照现在的速度什么时候用完；重置前用不完时为 nil。
    public var exhaustsAt: Date? {
        guard currentPerHour > 0, projectedPercent > Self.full else { return nil }
        return measuredAt.addingTimeInterval(remainingPercent / currentPerHour * Self.secondsPerHour)
    }

    /// 拿出过去最快的速度，并考虑其他窗口的限制，最多能用到多少；没有依据时为 nil。
    public var bestPercent: Double? {
        let byRecord = record.map { max($0.percentPerHour, currentPerHour) * hoursLeft }
        guard let gain = [byRecord, limit?.percent].compactMap({ $0 }).min() else { return nil }
        return min(Self.full, usedPercent + gain)
    }

    /// 是否会先被其他窗口卡住。
    public var isBlockedByLimit: Bool { limit.map { $0.percent < remainingPercent } ?? false }

    /// 最多能追到多少：通常是 100；会先被其他窗口卡住时，是卡住的位置。
    public var goalPercent: Double { isBlockedByLimit ? usedPercent + (limit?.percent ?? 0) : Self.full }
    /// 刚好在重置时追到 `goalPercent` 需要的速度（百分点/小时）。
    public var goalPerHour: Double { hoursLeft > 0 ? (goalPercent - usedPercent) / hoursLeft : 0 }
    /// 追到 `goalPercent` 的速度是现在的几倍；现在没有在用时为 nil。
    public var goalMultiplier: Double? { isIdle ? nil : goalPerHour / currentPerHour }
    /// 照现在的速度就会先被其他窗口卡住，再加快也没用。
    public var isStuck: Bool { isBlockedByLimit && projectedPercent >= goalPercent }

    /// 结论。
    public var verdict: Verdict {
        if projectedPercent > Self.onTimeRange.upperBound { return .early }
        if projectedPercent >= Self.onTimeRange.lowerBound { return .onTime }
        if let bestPercent, bestPercent < Self.onTimeRange.lowerBound { return .hard }
        return record == nil ? .unknown : .reachable
    }

    /// 想在重置时追到 `goalPercent`，还要再多开几个这样的任务。
    public func extraTasks(_ speed: TaskSpeed) -> Int {
        guard speed.percentPerHour > 0, hoursLeft > 0 else { return 0 }
        return max(0, Int(((goalPerHour - currentPerHour) / speed.percentPerHour).rounded(.up)))
    }
}
