import Contracts
import Foundation
import Testing

@testable import Quota

private let engine = QuotaAlertEngine(thresholds: [90, 50, 75], notifiesForecast: true, notifiesReset: true)

private func run(
    _ used: Double, resets: Date? = localTime(17), previous: QuotaWindow? = nil, exhaustsAt: Date? = nil,
    sent: Set<String> = []
) -> [QuotaAlert] {
    let forecast = QuotaForecast(
        windowID: "week", level: .critical, percentPerHour: nil, projectedPercentAtReset: nil,
        exhaustsAt: exhaustsAt, evenPacePercent: nil)
    return engine.alerts(
        previous: previous.map { QuotaSnapshot(takenAt: localTime(11), windows: [$0]) },
        current: QuotaSnapshot(takenAt: localTime(12), windows: [window("week", used: used, resets: resets)]),
        forecasts: ["week": forecast], sent: sent)
}

@Test func sendsOnlyHighestThresholdOnce() throws {
    let first = run(92)
    #expect(first.map(\.kind) == [.threshold(90)])
    let alert = try #require(first.first)
    #expect(alert.title == "Claude 本周额度已用 92%")
    #expect(alert.body == "今天 17:00 重置，还剩 8%。")
    let sent: Set = [alert.id]
    #expect(run(93, sent: sent).isEmpty)
    #expect(run(80, sent: sent).isEmpty)
    #expect(run(92, resets: localTime(17).addingTimeInterval(-90), sent: sent).isEmpty)
    #expect(run(92, resets: localTime(17, day: 27), sent: sent).count == 1)
}

@Test(arguments: [29, 30, 31])
func toleratesJitterAroundHalfHour(minute: Int) {
    let sent = Set(run(55, resets: localTime(17, 30)).map(\.id))
    #expect(run(55, resets: localTime(17, minute), sent: sent).isEmpty)
}

@Test func sendsHigherThresholdLater() {
    let sent = Set(run(55).map(\.id))
    #expect(run(76, sent: sent).map(\.kind) == [.threshold(75)])
}

@Test func sendsForecastOncePerPeriod() {
    let alerts = run(40, exhaustsAt: localTime(15))
    #expect(alerts.map(\.kind) == [.willExhaust])
    #expect(run(45, exhaustsAt: localTime(14), sent: Set(alerts.map(\.id))).isEmpty)
    #expect(run(100, exhaustsAt: localTime(15)).map(\.kind) == [.threshold(90)])
}

@Test func announcesResetAfterHighUsage() {
    let old = window("week", used: 80, resets: localTime(11, 30))
    let alerts = run(1, resets: localTime(17, day: 31), previous: old)
    #expect(alerts.map(\.kind) == [.reset])
    #expect(run(1, resets: nil, previous: old).map(\.kind) == [.reset])
    #expect(run(1, resets: nil, previous: old, sent: Set(alerts.map(\.id))).isEmpty)
    #expect(run(1, resets: localTime(11, 32), previous: old).isEmpty)
    let low = window("week", used: 30, resets: localTime(11, 30))
    #expect(run(1, resets: localTime(17, day: 31), previous: low).isEmpty)
}

private func leftover(
    _ used: Double, projected: Double, hoursLeft: Double, speed: Double = 2, id: String = QuotaWindow.weekID,
    pace: QuotaPace? = nil, sent: Set<String> = []
) -> [QuotaAlert] {
    let now = localTime(11)
    let engine = QuotaAlertEngine(
        thresholds: [], notifiesForecast: false, notifiesReset: false, notifiesLeftover: true)
    let current = window(id, used: used, resets: now.addingTimeInterval(hoursLeft * 3_600))
    let forecast = QuotaForecast(
        windowID: id, level: .comfortable, percentPerHour: speed, projectedPercentAtReset: projected, exhaustsAt: nil,
        evenPacePercent: nil)
    return engine.alerts(
        previous: nil, current: QuotaSnapshot(takenAt: now, windows: [current]), forecasts: [id: forecast],
        paces: pace.map { [id: $0] } ?? [:], sent: sent)
}

@Test func remindsWhenMuchIsLeftNearReset() throws {
    let alert = try #require(leftover(70, projected: 82, hoursLeft: 6).first)
    #expect(alert.kind == .leftover)
    #expect(alert.title == "Claude 本周额度快重置了，还剩 30%")
    #expect(alert.body == "今天 17:00 重置。照现在的速度会剩 18% 用不上，加快到 2.5 倍才能用完。")
    let idle = try #require(leftover(70, projected: 70, hoursLeft: 6, speed: 0).first)
    #expect(idle.body == "今天 17:00 重置。现在没有在用，每小时用掉 5.0% 才能用完。")
}

@Test func leftoverReminderRespectsOtherLimits() {
    // 5 小时窗口只够让本周用到 88%，提醒不能说「加快就能用完」。
    let body = { (speed: Double) -> String? in
        let pace = QuotaPace(
            windowID: QuotaWindow.weekID, usedPercent: 70, measuredAt: localTime(11), resetsAt: localTime(17),
            currentPerHour: speed, lookback: 900, costPerPercent: 60,
            limit: PaceLimit(windowID: QuotaWindow.sessionID, title: "5 小时窗口", percent: 18))
        return leftover(
            70, projected: pace.projectedPercent, hoursLeft: 6, speed: pace.expectedPerHour, pace: pace
        ).first?.body
    }
    #expect(body(2) == "今天 17:00 重置。照现在的速度会剩 18% 用不上，加快到 1.5 倍能用到 88%，再快 5 小时窗口就会先用完。")
    #expect(body(10) == "今天 17:00 重置。照现在的速度会剩 12% 用不上，5 小时窗口会先用完，再加快也没用。")
    #expect(body(0) == "今天 17:00 重置。现在没有在用，每小时用掉 3.0% 能用到 88%，再快 5 小时窗口就会先用完。")
}

@Test func leftoverReminderStaysQuietOtherwise() {
    #expect(leftover(70, projected: 82, hoursLeft: 30).isEmpty)
    #expect(leftover(70, projected: 95, hoursLeft: 6).isEmpty)
    #expect(leftover(70, projected: 70, hoursLeft: 0.2).isEmpty)
    #expect(leftover(10, projected: 20, hoursLeft: 2, id: QuotaWindow.sessionID).isEmpty)
}

@Test func leftoverReminderComesAtMostTwice() {
    let early = Set(leftover(50, projected: 60, hoursLeft: 20).map(\.id))
    #expect(early.count == 1)
    #expect(leftover(50, projected: 60, hoursLeft: 20, sent: early).isEmpty)
    #expect(leftover(50, projected: 60, hoursLeft: 5).count == 1)
    let late = Set(leftover(50, projected: 60, hoursLeft: 5).map(\.id))
    #expect(late.isDisjoint(with: early))
}
