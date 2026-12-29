import Contracts
import Foundation
import Quota

/// 为「重置前能不能用完」准备数据并测算。换算关系和历史纪录变化慢，隔一段时间才重算。
@MainActor
final class PaceTracker {
    private enum Span {
        static let hour: TimeInterval = 3_600
        static let day: TimeInterval = 86_400
        /// 在多长的历史里找最快的一段。
        static let records = 30 * day
        /// 读取多长的历史；比走势图多一周，最早的那个周期才完整。
        static let history = 37 * day
        /// 用多长的历史计算单个任务的消耗。
        static let tasks = 7 * day
        /// 历史隔多久重新读取。
        static let refresh: TimeInterval = 1_800
    }

    private let usage: any UsageRepository
    private let catalog: any ModelCatalog
    /// 各窗口每个百分点约合多少美元，键是窗口标识。
    private var costPerPercent: [String: Double] = [:]
    private var hourly: [UsagePoint] = []
    private var taskCosts: [String: Double] = [:]
    private var historyLoadedAt = Date.distantPast

    init(usage: any UsageRepository, catalog: any ModelCatalog) {
        self.usage = usage
        self.catalog = catalog
    }

    /// 按最新的官方读数，重新换算每个百分点约合多少费用。
    func calibrate(_ quota: QuotaSnapshot, history: [String: [QuotaSample]]) async {
        for window in quota.windows {
            var unit: Double?
            if let basis = PacePlanner.calibration(
                window: window, takenAt: quota.takenAt, samples: history[window.id] ?? [])
            {
                let spent = await cost(in: basis.interval, window: window)
                if spent > 0 { unit = spent / basis.percent }
            }
            costPerPercent[window.id] = unit
        }
    }

    /// 测算各窗口；数据不足的窗口不在结果里。
    func paces(_ quota: QuotaSnapshot, now: Date) async -> [String: QuotaPace] {
        await reloadHistory(now: now)
        var result: [String: QuotaPace] = [:]
        for window in quota.windows {
            guard let reset = window.resetsAt, reset > now, let unit = costPerPercent[window.id] else { continue }
            let timeLeft = reset.timeIntervalSince(now)
            let lookback = PacePlanner.lookback(for: window, timeLeft: timeLeft)
            let latest = DateInterval(start: now.addingTimeInterval(-lookback), end: now)
            let spent = await cost(in: latest, window: window)
            var pace = QuotaPace(
                windowID: window.id, usedPercent: window.usedPercent, measuredAt: now, resetsAt: reset,
                currentPerHour: spent / (lookback / Span.hour) / unit, lookback: lookback, costPerPercent: unit)
            pace.record = PacePlanner.peak(hourly: recent(now), window: window, duration: timeLeft).map {
                PaceRecord(percentPerHour: $0.costPerHour / unit, start: $0.start, duration: $0.duration)
            }
            pace.limit = PacePlanner.limit(
                for: window, windows: quota.windows, costPerPercent: costPerPercent, now: now)
            pace.taskSpeeds = speeds(window: window, unit: unit)
            result[window.id] = pace
        }
        return result
    }

    /// 估算以往各周期的走势；`readings` 是该窗口的官方读数。
    func pastCycles(_ window: QuotaWindow, readings: [QuotaSample], now: Date) async -> [QuotaSample] {
        await reloadHistory(now: now)
        return PacePlanner.pastCycles(
            window: window, hourly: hourly, costPerPercent: costPerPercent[window.id] ?? 0, readings: readings)
    }

    private func recent(_ now: Date) -> [UsagePoint] {
        hourly.filter { $0.start >= now.addingTimeInterval(-Span.records) }
    }

    private func reloadHistory(now: Date) async {
        guard now.timeIntervalSince(historyLoadedAt) > Span.refresh else { return }
        let records = DateInterval(start: now.addingTimeInterval(-Span.history), end: now)
        let tasks = DateInterval(start: now.addingTimeInterval(-Span.tasks), end: now)
        do {
            hourly = try await usage.points(in: records, bucket: .hour, models: nil)
            taskCosts = PacePlanner.taskCosts(
                points: try await usage.points(in: tasks, bucket: .tenMinutes, models: nil),
                concurrency: try await usage.concurrency(in: tasks, bucket: .tenMinutes), bucket: .tenMinutes)
            historyLoadedAt = now
        } catch {
            // 读不到历史时仍能给出现在的速度，下次再试。
        }
    }

    private func cost(in interval: DateInterval, window: QuotaWindow) async -> Double {
        let used = (try? await usage.modelUsage(in: interval)) ?? []
        return used.filter { window.covers($0.model) }
            .reduce(0) { $0 + $1.totals.costUSD }
    }

    /// 各系列最新一代模型的单个任务速度，从快到慢。
    private func speeds(window: QuotaWindow, unit: Double) -> [TaskSpeed] {
        taskCosts.filter { model, _ in window.covers(model) && catalog.info(for: model).generation == 0 }
            .map { TaskSpeed(model: $0.key, percentPerHour: $0.value / unit) }
            .sorted { ($1.percentPerHour, $0.model) < ($0.percentPerHour, $1.model) }
    }
}
