import Contracts
import DesignKit
import Foundation

/// 占比条里的一项：一家、一个模型，或合并后的其他模型。
struct ShareSlice: Identifiable, Equatable {
    var model: ModelInfo
    var share: Double
    var id: String { model.id }
}

/// 某个模型正在工作的数量。
struct ModelCount: Identifiable, Equatable {
    var model: ModelInfo
    var count: Int
    var id: String { model.id }
}

/// 「总览」页的文案与取舍规则。
enum OverviewText {
    private static let wordJoiner = "\u{2060}"

    static func level(_ window: QuotaWindow, _ forecast: QuotaForecast?) -> QuotaLevel {
        if window.usedPercent >= TrendMath.fullPercent { return .exhausted }
        return forecast?.level ?? .comfortable
    }

    /// 一家的几份额度里默认看本周总额度；没有时取最紧张的：级别最高，同级取已用最多，再同则取靠前的。
    static func defaultWindowID(_ windows: [QuotaWindow], forecasts: [String: QuotaForecast]) -> String? {
        if let primary = windows.first(where: \.isPrimary) { return primary.id }
        let rank = { (window: QuotaWindow) in (level(window, forecasts[window.id]), window.usedPercent) }
        return windows.reversed().max { rank($0) < rank($1) }?.id
    }

    /// 预测文案，按逗号分成若干段，窄的时候分行。
    static func prediction(
        _ window: QuotaWindow, _ forecast: QuotaForecast?, now: Date, calendar: Calendar = .current
    ) -> [String] {
        if isWaitingForReading(window, now: now) { return ["正在等待新读数"] }
        if level(window, forecast) == .exhausted { return ["已用完", "等待重置"] }
        guard let reset = window.resetsAt else { return ["还没开始使用"] }
        if let end = forecast?.exhaustsAt, end < reset {
            return [
                "预计\(Fmt.moment(end, now: now, calendar: calendar)) 用完",
                "比重置早 \(Fmt.duration(reset.timeIntervalSince(end)))",
            ]
        }
        if let projected = forecast?.projectedPercentAtReset {
            if projected >= QuotaPace.onTimeRange.lowerBound {
                let isIdle = forecast?.percentPerHour.map { $0 < QuotaPace.idlePerHour } ?? false
                return isIdle ? ["差不多用完了"] : ["照现在的速度", "重置前刚好用完"]
            }
            return ["照现在的速度", "重置时约 \(Fmt.percent(projected))"]
        }
        return ["再过几分钟就能给出预测"]
    }

    /// 还给不出测算时的说明。
    static func missingPace(_ window: QuotaWindow, state: OverviewState) -> (title: String, details: [String]) {
        if state.hasLapsedPlan(window.vendor) { return (LapsedPlanText.title, [LapsedPlanText.advice]) }
        if isWaitingForReading(window, now: state.now) {
            return ("已重置，正在等待新读数", ["读到新的额度以后，这里会重新测算"])
        }
        if window.usedPercent >= TrendMath.fullPercent {
            let line = resetLine(window, now: state.now).joined(separator: " · ")
            return ("这份额度已经用完", [line.isEmpty ? "等待重置" : line] + otherModels(window, state: state))
        }
        guard window.resetsAt != nil else { return ("还没开始使用", ["开始使用后，这里会告诉你重置前能不能用完"]) }
        switch state.ingest {
        case .idle, .indexing: return ("正在计算", ["读完本机记录就能算出现在的速度"])
        case .failed: return ("暂时算不出来", ["没能读取本机记录，所以不知道现在的速度"])
        case .ready: return ("刚开始，还算不准", ["这份额度用到 3% 以后就能测算"])
        }
    }

    /// 已经过了重置时间，手上的还是重置前的读数。
    private static func isWaitingForReading(_ window: QuotaWindow, now: Date) -> Bool {
        window.resetsAt.map { $0 <= now } ?? false
    }

    /// 某个模型的额度用完后，提示其他模型还能不能用。
    private static func otherModels(_ window: QuotaWindow, state: OverviewState) -> [String] {
        let week = state.windows(window.vendor).first(where: \.isPrimary)
        guard window.family != nil, let week, week.remainingPercent > 0 else { return [] }
        return ["其他模型还能用：\(week.title)还剩 \(Fmt.percent(week.remainingPercent))"]
    }

    /// 在字与字之间放上不可见的连接符，换行时不会从中间断开。
    private static func unbroken(_ text: String) -> String {
        text.map(String.init).joined(separator: wordJoiner)
    }

    /// 以往几次重置时用到多少，例如 `前几次重置时约用到：12月12日 38% · 12月19日 39%`；没有时返回 nil。
    static func pastCycles(
        _ window: QuotaWindow, samples: [QuotaSample], now: Date, limit: Int = 4, calendar: Calendar = .current
    ) -> String? {
        let isWeekly = window.duration >= QuotaWindow.weekDuration
        let items = FinishedCycle.all(in: samples, now: now).suffix(limit).map { cycle in
            let time =
                isWeekly
                ? Fmt.day(cycle.resetsAt, calendar: calendar)
                : Fmt.moment(cycle.resetsAt, now: now, calendar: calendar)
            return unbroken("\(time) \(Fmt.percent(cycle.percent))")
        }
        return items.isEmpty ? nil : "前几次重置时约用到：" + items.joined(separator: " · ")
    }

    static func resetLine(_ window: QuotaWindow, now: Date, calendar: Calendar = .current) -> [String] {
        guard let reset = window.resetsAt else { return [] }
        let moment = Fmt.moment(reset, now: now, calendar: calendar)
        if isWaitingForReading(window, now: now) { return ["\(moment) 已重置"] }
        return ["\(Fmt.duration(reset.timeIntervalSince(now)))后重置", moment]
    }

    static func updated(_ takenAt: Date, now: Date) -> String {
        let ago = Fmt.ago(takenAt, now: now)
        return ago == "刚刚" ? "刚刚更新" : "更新于 \(ago)"
    }

    /// 与昨天同一时刻相比；昨天没有数据时为 nil。
    static func comparison(today: Double, yesterday: Double?) -> String? {
        guard let yesterday, yesterday > 0 else { return nil }
        let change = Int(((today - yesterday) / yesterday * 100).rounded())
        if change == 0 { return "和昨天此时持平" }
        return "比昨天此时\(change > 0 ? "多" : "少") \(abs(change))%"
    }

    /// 按费用算占比：用了不止一家时按家分，只用了一家时按模型分；超过 `limit` 项时，末尾几项合并为「其他」。
    static func shares(_ usage: [ModelUsage], catalog: any ModelCatalog, limit: Int = 5) -> [ShareSlice] {
        let used = usage.filter { $0.totals.costUSD > 0 }.sorted { $0.totals.costUSD > $1.totals.costUSD }
        let total = used.reduce(0) { $0 + $1.totals.costUSD }
        let vendors = Dictionary(grouping: used) { ModelID.vendor($0.model) }
        if vendors.count > 1 {
            return vendors.sorted { $0.key.order < $1.key.order }.map { vendor, items in
                ShareSlice(model: .whole(vendor), share: items.reduce(0) { $0 + $1.totals.costUSD } / total)
            }
        }
        let named = used.count > limit ? limit - 1 : used.count
        var result = used.prefix(named).map {
            ShareSlice(model: catalog.info(for: $0.model), share: $0.totals.costUSD / total)
        }
        if used.count > named {
            let other = ModelInfo(id: "__other__", displayName: "其他", family: .other, generation: 0, price: nil)
            let rest = used.dropFirst(named).reduce(0) { $0 + $1.totals.costUSD }
            result.append(ShareSlice(model: other, share: rest / total))
        }
        return result
    }

    /// 正在工作的模型，数量多的在前。
    static func busyModels(_ counts: [String: Int], catalog: any ModelCatalog) -> [ModelCount] {
        counts.map { ModelCount(model: catalog.info(for: $0.key), count: $0.value) }
            .sorted {
                ($1.count, $0.model.family.order, $0.model.generation, $0.id)
                    < ($0.count, $1.model.family.order, $1.model.generation, $1.id)
            }
    }

    /// 需要留意的任务说明；都为 0 时返回 nil。
    static func attention(_ agents: [RunningAgent]) -> String? {
        let waiting = agents.filter { $0.status == .waiting }.count
        let stalled = agents.filter { $0.status == .stalled }.count
        var parts: [String] = []
        if waiting > 0 { parts.append("\(waiting) 个等你处理") }
        if stalled > 0 { parts.append("\(stalled) 个长时间没有输出") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// 栅格列数：放得下几列就几列，但避免最后一行只剩一张。
    static func columnCount(items: Int, width: Double, minWidth: Double, gap: Double) -> Int {
        guard items > 1 else { return 1 }
        var columns = max(1, min(items, Int((width + gap) / (minWidth + gap))))
        while columns > 1, columns < items, items % columns == 1 { columns -= 1 }
        return columns
    }
}
