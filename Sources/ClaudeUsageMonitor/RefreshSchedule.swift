import Contracts
import Foundation

/// 决定下一次读取额度的时间：有任务时按设置的间隔，闲置时放慢，出错时逐步退避，窗口一重置就更新。
struct RefreshSchedule {
    static let idleInterval: TimeInterval = 30 * 60
    static let maximumBackoff: TimeInterval = 30 * 60
    static let delayAfterReset: TimeInterval = 20

    static func next(
        after now: Date, interval: TimeInterval, failures: Int, isIdle: Bool, windows: [QuotaWindow]
    ) -> Date {
        if failures > 0 {
            let backoff = min(maximumBackoff, interval * pow(2, Double(failures - 1)))
            return now.addingTimeInterval(max(interval, backoff))
        }
        let regular = now.addingTimeInterval(isIdle ? max(interval, idleInterval) : interval)
        let resets = windows.compactMap(\.resetsAt).map { $0.addingTimeInterval(delayAfterReset) }.filter { $0 > now }
        return min(regular, resets.min() ?? regular)
    }
}
