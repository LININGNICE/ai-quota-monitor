import Contracts
import Foundation

/// 走势图的时间范围。
enum TrendRange: String, CaseIterable, Identifiable {
    case cycle, day, week, month

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cycle: "本周期"
        case .day: "24 小时"
        case .week: "7 天"
        case .month: "30 天"
        }
    }

    /// 历史范围的长度；本周期由窗口决定，返回 nil。
    var span: TimeInterval? {
        let oneDay: TimeInterval = 86_400
        switch self {
        case .cycle: return nil
        case .day: return oneDay
        case .week: return 7 * oneDay
        case .month: return 30 * oneDay
        }
    }
}

/// 同一周期内、同一来源的一段连续折线。
struct TrendSegment: Identifiable, Equatable {
    var id: Int
    var source: QuotaSample.Source
    var samples: [QuotaSample]
}

/// 从当前时刻到重置的预测线。
struct TrendProjection: Equatable {
    var from: Date
    var fromPercent: Double
    var to: Date
    var toPercent: Double
    /// 是否在重置前到达 100%。
    var exhausts: Bool
}

/// 走势图要画的全部内容。
struct TrendData: Equatable {
    var domain: ClosedRange<Date>
    var samples: [QuotaSample]
    var segments: [TrendSegment]
    var resets: [Date]
    var projection: TrendProjection?
    /// 从现在起刚好在重置时用完的走势。
    var target: TrendProjection?
    /// 时间轴是否延伸到重置时刻。
    var showsFuture: Bool

    var yMax: Double { TrendMath.yMax(samples.map(\.usedPercent)) }
    var hasOfficial: Bool { segments.contains { $0.source == .official } }
    var hasEstimated: Bool { segments.contains { $0.source == .estimated } }
}

/// 走势图的纯计算。
enum TrendMath {
    /// 重置时间相差超过该值就算新周期（秒）。
    static let resetTolerance: TimeInterval = 300
    static let fullPercent = 100.0
    private static let yStep = 10.0

    static func isNewPeriod(_ previous: Date?, _ next: Date?) -> Bool {
        switch (previous, next) {
        case (nil, nil): false
        case (let old?, let new?): abs(new.timeIntervalSince(old)) > resetTolerance
        default: true
        }
    }

    /// 按周期切分；参数须按时间升序。
    static func periods(_ samples: [QuotaSample]) -> [[QuotaSample]] {
        samples.reduce(into: []) { result, sample in
            if let last = result.last?.last, !isNewPeriod(last.resetsAt, sample.resetsAt) {
                result[result.count - 1].append(sample)
            } else {
                result.append([sample])
            }
        }
    }

    /// 切成可画的线段：周期之间断开；同一周期内来源变化时，新段从上一段末点接起。
    static func segments(_ samples: [QuotaSample]) -> [TrendSegment] {
        var result: [TrendSegment] = []
        for period in periods(samples) {
            var previous: QuotaSample?
            for sample in period {
                if let previous, previous.source == sample.source {
                    result[result.count - 1].samples.append(sample)
                } else {
                    let joined = previous.map { [$0, sample] } ?? [sample]
                    result.append(TrendSegment(id: result.count, source: sample.source, samples: joined))
                }
                previous = sample
            }
        }
        return result
    }

    /// 抽稀：每个时间格只留最高点，另外保留整段的首尾和最高点。
    static func thinned(_ samples: [QuotaSample], bucket: TimeInterval) -> [QuotaSample] {
        guard bucket > 0, samples.count > 2 else { return samples }
        var best: [Int: Int] = [:]
        var top = 0
        for (index, sample) in samples.enumerated() {
            let key = Int((sample.at.timeIntervalSince1970 / bucket).rounded(.down))
            if best[key].map({ samples[$0].usedPercent <= sample.usedPercent }) ?? true { best[key] = index }
            if sample.usedPercent > samples[top].usedPercent { top = index }
        }
        let kept = Set(best.values).union([0, top, samples.count - 1])
        return kept.sorted().map { samples[$0] }
    }

    /// 时间范围内发生过的重置时刻。
    static func resets(_ samples: [QuotaSample], in domain: ClosedRange<Date>) -> [Date] {
        let groups = periods(samples)
        return zip(groups, groups.dropFirst()).compactMap { old, new in
            guard let last = old.last, let first = new.first else { return nil }
            let moment = min(last.resetsAt ?? first.at, first.at)
            return domain.contains(moment) ? moment : nil
        }
    }

    static func projection(
        window: QuotaWindow, forecast: QuotaForecast?, now: Date
    ) -> TrendProjection? {
        guard let reset = window.resetsAt, reset > now, window.usedPercent < fullPercent,
            let projected = forecast?.projectedPercentAtReset
        else { return nil }
        let used = window.usedPercent
        guard projected > fullPercent || forecast?.exhaustsAt != nil else {
            return TrendProjection(
                from: now, fromPercent: used, to: reset, toPercent: max(used, projected), exhausts: false)
        }
        let ratio = projected > used ? (fullPercent - used) / (projected - used) : 1
        let estimated = now.addingTimeInterval(reset.timeIntervalSince(now) * min(1, ratio))
        let end = min(reset, forecast?.exhaustsAt ?? estimated)
        return TrendProjection(from: now, fromPercent: used, to: end, toPercent: fullPercent, exhausts: true)
    }

    static func target(window: QuotaWindow, now: Date) -> TrendProjection? {
        guard let reset = window.resetsAt, reset > now, window.usedPercent < fullPercent else { return nil }
        return TrendProjection(
            from: now, fromPercent: window.usedPercent, to: reset, toPercent: fullPercent, exhausts: true)
    }

    static func data(
        range: TrendRange, window: QuotaWindow, history: [QuotaSample], forecast: QuotaForecast?, now: Date
    ) -> TrendData? {
        let sorted = history.sorted { $0.at < $1.at }
        if let span = range.span {
            // 一天之内就要重置时，24 小时图延伸到重置时刻，方便看清最后几小时。
            let next = window.resetsAt.flatMap { $0 > now && $0.timeIntervalSince(now) <= span ? $0 : nil }
            let end = range == .day ? next : nil
            let domain = now.addingTimeInterval(-span)...(end ?? now)
            let inside = sorted.filter { $0.at >= domain.lowerBound && $0.at <= now }
            let future = end.flatMap { _ in future(window: window, forecast: forecast, last: inside.last, now: now) }
            return TrendData(
                domain: domain, samples: inside, segments: segments(inside), resets: resets(inside, in: domain),
                projection: future?.projection, target: future?.target, showsFuture: end != nil)
        }
        guard let start = window.startsAt, let reset = window.resetsAt, start < reset else { return nil }
        let inside = sorted.filter { $0.at >= start && $0.at <= now && !isNewPeriod($0.resetsAt, reset) }
        let future = future(window: window, forecast: forecast, last: inside.last, now: now)
        return TrendData(
            domain: start...reset, samples: inside, segments: segments(inside), resets: [],
            projection: future.projection, target: future.target, showsFuture: true)
    }

    private static func future(
        window: QuotaWindow, forecast: QuotaForecast?, last: QuotaSample?, now: Date
    ) -> (projection: TrendProjection?, target: TrendProjection?) {
        // 最后一个读数属于上个周期时不能接上。
        let last = last.flatMap { isNewPeriod($0.resetsAt, window.resetsAt) ? nil : $0 }
        return (
            joined(projection(window: window, forecast: forecast, now: now), to: last),
            joined(target(window: window, now: now), to: last)
        )
    }

    /// 预测线从最后一个读数接起，避免与实线之间露出断口。
    private static func joined(_ projection: TrendProjection?, to last: QuotaSample?) -> TrendProjection? {
        guard var result = projection, let last, last.usedPercent <= result.toPercent else { return projection }
        result.from = last.at
        result.fromPercent = last.usedPercent
        return result
    }

    static func yMax(_ values: [Double]) -> Double {
        let top = values.max() ?? 0
        return top <= fullPercent ? fullPercent : (top / yStep).rounded(.up) * yStep
    }

    /// 最接近指定时刻的采样；参数须按时间升序。
    static func nearest(_ samples: [QuotaSample], to date: Date) -> QuotaSample? {
        var low = 0
        var high = samples.count
        while low < high {
            let middle = (low + high) / 2
            if samples[middle].at < date { low = middle + 1 } else { high = middle }
        }
        let candidates = [low - 1, low].filter { samples.indices.contains($0) }.map { samples[$0] }
        return candidates.min { abs($0.at.timeIntervalSince(date)) < abs($1.at.timeIntervalSince(date)) }
    }

    /// 表格行：新的在上，最多 `limit` 行；同一时刻既有估算又有官方读数时，只留官方读数。
    static func tableRows(_ samples: [QuotaSample], limit: Int = 200) -> [QuotaSample] {
        let official = Set(samples.filter { $0.source == .official }.map(\.at))
        let rows = samples.filter { $0.source == .official || !official.contains($0.at) }
        return Array(rows.suffix(limit).reversed())
    }
}
