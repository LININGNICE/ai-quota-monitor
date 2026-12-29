import Contracts
import Foundation
import Testing

@testable import DesignKit

private let hour: TimeInterval = 3_600
private let now = Date(timeIntervalSince1970: 1_798_245_000)
private let tokyo: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
    return calendar
}()

private func pace(_ speed: Double, used: Double = 70, record: Double? = nil, limit: Double? = nil) -> QuotaPace {
    QuotaPace(
        windowID: "week", usedPercent: used, measuredAt: now, resetsAt: now.addingTimeInterval(6 * hour),
        currentPerHour: speed, lookback: hour, costPerPercent: 60,
        record: record.map { PaceRecord(percentPerHour: $0, start: now, duration: 6 * hour) },
        limit: limit.map { PaceLimit(windowID: "session", title: "5 小时窗口", percent: $0) })
}

private func detail(_ pace: QuotaPace) -> String { PaceText.detail(pace, now: now, calendar: tokyo) }

@Test func headlinesAnswerDirectly() {
    #expect(PaceText.headline(pace(2, record: 6)) == "加快到 2.5 倍就能用完")
    #expect(PaceText.headline(pace(2)) == "加快到 2.5 倍才能用完")
    #expect(PaceText.headline(pace(2, record: 3)) == "很难全部用完，照现在会剩 18%")
    #expect(PaceText.headline(pace(5, record: 6)) == "照现在的速度，重置前刚好用完")
    #expect(PaceText.headline(pace(10, record: 6)) == "照现在的速度，会提前 3 小时用完")
    #expect(PaceText.headline(pace(0, record: 6)) == "现在没有在用，还剩 30%")
}

@Test func detailsExplainWhy() {
    #expect(detail(pace(2, record: 6)) == "照现在的速度，重置时会剩 18% 用不上。你最快的 6 小时里每小时用过 6.0%，来得及。")
    #expect(detail(pace(2, record: 3)) == "要加快到 2.5 倍才能用完，比你最快的 6 小时还快。照最快的速度，最多能用到 88%。")
    #expect(detail(pace(2, record: 6, limit: 15)) == "5 小时窗口的额度会先用完，重置前最多能用到 85%。")
    #expect(detail(pace(10, record: 6)) == "今天 12:30 就会用完。放慢到现在的 0.5 倍，才能撑到重置。")
    #expect(detail(pace(0)) == "每小时用掉 5.0% 才能用完。")
}

@Test func blockedPaceNeverPromisesToFinish() {
    // 5 小时窗口只够用到 88%；最快的速度到 85%。
    let slow = pace(0.5, record: 2.5, limit: 18)
    #expect(detail(slow) == "5 小时窗口的额度会先用完，重置前最多能用到 88%。照你最快的速度只能用到 85%。")
    #expect(PaceText.summary(slow) == "照现在会剩 27%，最多能用到 88%")
}

@Test func almostUsedUpWhileIdle() {
    let idle = pace(0, used: 98, record: 6)
    #expect(PaceText.headline(idle) == "差不多用完了，还剩 2%")
    #expect(detail(idle) == "现在没有在用。剩得不多，不用也不算浪费。")
    #expect(PaceText.summary(idle) == "差不多用完了，还剩 2%")
    // 只有零星几次请求时，速度显示为 0%，也算没有在用。
    #expect(PaceText.headline(pace(0.001, record: 6)) == "现在没有在用，还剩 30%")
}

@Test func summariesFitTheMenu() {
    #expect(PaceText.summary(pace(2, record: 6)) == "照现在会剩 18%，加快到 2.5 倍能用完")
    #expect(PaceText.summary(pace(2, record: 3)) == "照现在会剩 18%，最多能用到 88%")
    #expect(PaceText.summary(pace(10)) == "照现在会提前 3 小时用完")
    #expect(PaceText.summary(pace(0)) == "现在没有在用，每小时用 5.0% 才能用完")
}

@Test(arguments: [(200_000.0, "2 天"), (22_300, "6 小时"), (1_500, "25 分钟"), (20, "即将重置")])
func countdowns(value: Double, expected: String) { #expect(Fmt.countdown(value) == expected) }

@Test func explainsTasksWithoutModel() {
    let agent = { (id: String, model: String?) in
        RunningAgent(id: id, sessionID: id, title: id, project: "/", model: model, status: .busy)
    }
    let snapshot = { RunningSnapshot(takenAt: now, agents: $0) }
    #expect(RunningText.unidentified(snapshot([agent("a", "claude-opus-5-6")])) == nil)
    #expect(
        RunningText.unidentified(snapshot([agent("a", "claude-opus-5-6"), agent("b", nil)]))?.hasPrefix("另有 1 个")
            == true)
    #expect(RunningText.unidentified(snapshot([agent("b", nil)]))?.hasPrefix("有 1 个") == true)
}

@Test func lengthUsesTheClosestUnit() {
    #expect(PaceText.length(hour / 4) == "15 分钟")
    #expect(PaceText.length(hour) == "1 小时")
    #expect(PaceText.length(24 * hour) == "24 小时")
}
