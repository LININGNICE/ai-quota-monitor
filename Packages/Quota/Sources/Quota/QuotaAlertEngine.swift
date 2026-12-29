import Contracts
import Foundation

/// 判断哪些情况需要提醒。
///
/// 去重方法：提醒 `id` 的格式是 `窗口|类型|周期重置时间（秒）|阈值`。调用方只需把发过的 `id`
/// 原样存下来，下次放进 `sent`。引擎从 `sent` 里解析出周期时间，相差 30 分钟以内视为同一周期
/// （不做整点取整，避免抖动正好跨过取整边界）；同一周期发过相同或更高阈值就不再发。
public struct QuotaAlertEngine: Sendable {
    /// 每周重置前多少小时提醒「还剩很多」，从早到晚。
    private static let leftoverHours = [24, 6]
    /// 照现在的速度会剩下这么多百分点才提醒。
    private static let minimumLeftover = 10.0
    /// 离重置太近，提醒了也来不及。
    private static let minimumHoursLeft = 0.5
    private static let secondsPerHour = 3_600.0

    /// 触发提醒的已用百分比，升序。
    public var thresholds: [Int]
    /// 预计提前用完时是否提醒。
    public var notifiesForecast: Bool
    /// 窗口重置时是否提醒。
    public var notifiesReset: Bool
    /// 每周额度快重置却还剩很多时是否提醒。
    public var notifiesLeftover: Bool

    /// 创建规则。
    public init(
        thresholds: [Int], notifiesForecast: Bool, notifiesReset: Bool, notifiesLeftover: Bool = false
    ) {
        self.thresholds = thresholds.sorted()
        self.notifiesForecast = notifiesForecast
        self.notifiesReset = notifiesReset
        self.notifiesLeftover = notifiesLeftover
    }

    /// 比较前后两次读数，返回还没有发过的提醒。
    /// - Parameters:
    ///   - previous: 上一次读数。
    ///   - current: 这一次读数。
    ///   - forecasts: 各窗口的预测，键是窗口标识。
    ///   - paces: 各窗口的测算；没有时只按预测提醒。
    ///   - sent: 已发提醒的 `id`。
    public func alerts(
        previous: QuotaSnapshot?, current: QuotaSnapshot, forecasts: [String: QuotaForecast],
        paces: [String: QuotaPace] = [:], sent: Set<String>
    ) -> [QuotaAlert] {
        let history = sent.compactMap(AlertKey.init(id:))
        var alerts: [QuotaAlert] = []
        for window in current.windows {
            let old = previous?.windows.first { $0.id == window.id }
            let text = AlertText(window: window, now: current.takenAt)
            if notifiesReset, let old, let alert = resetAlert(old: old, text: text, history: history) {
                alerts.append(alert)
            }
            if let alert = thresholdAlert(text: text, history: history) { alerts.append(alert) }
            let exhaustsAt = forecasts[window.id]?.exhaustsAt
            if notifiesForecast, let exhaustsAt, let alert = forecastAlert(exhaustsAt, text: text, history: history) {
                alerts.append(alert)
            }
            if notifiesLeftover, let forecast = forecasts[window.id],
                let alert = leftoverAlert(forecast, pace: paces[window.id], text: text, history: history)
            {
                alerts.append(alert)
            }
        }
        return alerts
    }

    private func leftoverAlert(
        _ forecast: QuotaForecast, pace: QuotaPace?, text: AlertText, history: [AlertKey]
    ) -> QuotaAlert? {
        let window = text.window
        guard window.isPrimary, let resetsAt = window.resetsAt,
            let projected = forecast.projectedPercentAtReset,
            QuotaThreshold.exhausted - projected >= Self.minimumLeftover
        else { return nil }
        let hoursLeft = resetsAt.timeIntervalSince(text.now) / Self.secondsPerHour
        guard hoursLeft >= Self.minimumHoursLeft,
            let reached = Self.leftoverHours.last(where: { hoursLeft <= Double($0) })
        else { return nil }
        // 越临近重置，级别越高：晚的提醒发过以后，早的不会再发。
        let key = AlertKey(
            windowID: window.id, type: .leftover, period: resetsAt, level: Int(QuotaThreshold.exhausted) - reached)
        guard !history.contains(where: { $0.covers(key) }) else { return nil }
        return text.leftover(
            projected: projected, needed: window.remainingPercent / hoursLeft,
            current: pace?.currentPerHour ?? forecast.percentPerHour ?? 0,
            blocked: pace?.isBlockedByLimit == true ? pace : nil, key: key)
    }

    private func thresholdAlert(text: AlertText, history: [AlertKey]) -> QuotaAlert? {
        let window = text.window
        guard let reached = thresholds.last(where: { Double($0) <= window.usedPercent }) else { return nil }
        let key = AlertKey(windowID: window.id, type: .threshold, period: window.resetsAt, level: reached)
        guard !history.contains(where: { $0.covers(key) }) else { return nil }
        return text.threshold(key: key)
    }

    private func forecastAlert(_ exhaustsAt: Date, text: AlertText, history: [AlertKey]) -> QuotaAlert? {
        let window = text.window
        guard window.usedPercent < QuotaThreshold.exhausted else { return nil }
        let key = AlertKey(windowID: window.id, type: .forecast, period: window.resetsAt, level: 0)
        guard !history.contains(where: { $0.covers(key) }) else { return nil }
        return text.forecast(exhaustsAt: exhaustsAt, key: key)
    }

    private func resetAlert(old: QuotaWindow, text: AlertText, history: [AlertKey]) -> QuotaAlert? {
        guard old.usedPercent >= QuotaThreshold.tight, let ended = old.resetsAt else { return nil }
        let isNewPeriod =
            text.window.resetsAt.map { $0.timeIntervalSince(ended) > AlertKey.periodTolerance }
            ?? (ended <= text.now)
        let key = AlertKey(windowID: old.id, type: .reset, period: ended, level: 0)
        guard isNewPeriod, !history.contains(where: { $0.covers(key) }) else { return nil }
        return text.reset(key: key)
    }
}
