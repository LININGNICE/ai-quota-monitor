import Contracts
import Foundation
import Quota

/// 把官方读数和本机估算拼成一条完整走势。
struct HistoryComposer {
    /// 重置时间相差在此范围内视为同一周期。
    static let periodTolerance: TimeInterval = 300
    /// 窗口开始后很快就有官方读数时，不需要估算。
    static let minimumGap: TimeInterval = 600

    let usage: any UsageRepository

    /// 合并应用自己记下的读数和对话记录里带的读数。两边有先后误差，同一周期内只升不降。
    static func merge(_ own: [QuotaSample], _ logged: [QuotaSample]) -> [QuotaSample] {
        guard !logged.isEmpty else { return own }
        var result: [QuotaSample] = []
        for var sample in (own + logged).sorted(by: { $0.at < $1.at }) {
            if let last = result.last, isSamePeriod(last.resetsAt, sample.resetsAt) {
                sample.usedPercent = max(sample.usedPercent, last.usedPercent)
            }
            result.append(sample)
        }
        return result
    }

    private static func isSamePeriod(_ first: Date?, _ second: Date?) -> Bool {
        guard let first, let second else { return first == second }
        return abs(first.timeIntervalSince(second)) <= periodTolerance
    }

    /// `official` 是该窗口的历史读数，按时间升序。
    func compose(window: QuotaWindow, official: [QuotaSample], takenAt: Date) async -> [QuotaSample] {
        guard let start = window.startsAt, let anchor = anchor(window: window, official: official, takenAt: takenAt),
            anchor.at.timeIntervalSince(start) > Self.minimumGap
        else { return official }
        let bucket: TimeBucket = window.duration > QuotaWindow.sessionDuration ? .hour : .tenMinutes
        let interval = DateInterval(start: start, end: anchor.at)
        guard let all = try? await usage.points(in: interval, bucket: bucket, models: nil) else { return official }
        let points = all.filter { window.covers($0.model) }
        var anchored = window
        anchored.usedPercent = anchor.usedPercent
        let estimated = QuotaEstimator.estimate(window: anchored, takenAt: anchor.at, points: points)
        return (official + estimated).sorted { $0.at < $1.at }
    }

    /// 本周期的第一次官方读数；估算只补它之前的部分。
    private func anchor(window: QuotaWindow, official: [QuotaSample], takenAt: Date) -> QuotaSample? {
        guard let reset = window.resetsAt else { return nil }
        return official.first { sample in
            sample.resetsAt != nil && Self.isSamePeriod(sample.resetsAt, reset)
        }
            ?? QuotaSample(
                windowID: window.id, at: takenAt, usedPercent: window.usedPercent, resetsAt: reset, source: .official)
    }
}
