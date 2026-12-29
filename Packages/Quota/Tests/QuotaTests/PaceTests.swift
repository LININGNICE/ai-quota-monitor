import Contracts
import Foundation
import Testing

@testable import Quota

private let hour: TimeInterval = 3_600
private let now = localTime(11)
private let reset = localTime(17)

private func spend(_ at: Date, _ cost: Double, _ model: String = "claude-opus-5-6") -> UsagePoint {
    UsagePoint(start: at, model: model, tokens: .zero, costUSD: cost, requests: 1)
}

private func reading(_ at: Date, _ percent: Double, resets: Date) -> QuotaSample {
    QuotaSample(windowID: "week", at: at, usedPercent: percent, resetsAt: resets, source: .official)
}

private func pace(used: Double, speed: Double, record: Double? = nil, limit: Double? = nil) -> QuotaPace {
    QuotaPace(
        windowID: "week", usedPercent: used, measuredAt: now, resetsAt: reset, currentPerHour: speed, lookback: hour,
        costPerPercent: 60,
        record: record.map { PaceRecord(percentPerHour: $0, start: localTime(1), duration: 6 * hour) },
        limit: limit.map { PaceLimit(windowID: "session", title: "5 小时窗口", percent: $0) })
}

@Test func looksAtRecentSpeedNearReset() {
    let week = window("week", used: 50, resets: reset)
    #expect(PacePlanner.lookback(for: week, timeLeft: 6 * hour) == hour / 4)
    #expect(PacePlanner.lookback(for: week, timeLeft: 20 * hour) == 3 * hour)
    #expect(PacePlanner.lookback(for: week, timeLeft: 80 * hour) == 24 * hour)
    #expect(PacePlanner.lookback(for: window(used: 50, resets: reset), timeLeft: 2 * hour) == hour)
}

@Test func answersWhetherQuotaCanBeUsedUp() {
    let slow = pace(used: 70, speed: 2, record: 6)
    #expect(slow.neededPerHour == 5)
    #expect(slow.multiplier == 2.5)
    #expect(slow.projectedPercent == 82)
    #expect(slow.leftoverPercent == 18)
    #expect(slow.verdict == .reachable)
    #expect(slow.extraTasks(TaskSpeed(model: "m", percentPerHour: 0.4)) == 8)

    let hard = pace(used: 70, speed: 2, record: 3)
    #expect(hard.verdict == .hard)
    #expect(hard.bestPercent == 88)
    // 现在已经比过去最快还快时，按现在的速度算。
    #expect(pace(used: 70, speed: 4, record: 3).bestPercent == 94)

    let blocked = pace(used: 70, speed: 2, record: 6, limit: 15)
    #expect(blocked.verdict == .hard)
    #expect(blocked.isBlockedByLimit)
    #expect(blocked.bestPercent == 85)
    // 想追到的目标是 85%：每小时 2.5%，比现在多 0.5%。
    #expect(blocked.goalPercent == 85)
    #expect(blocked.goalPerHour == 2.5)
    #expect(blocked.goalMultiplier == 1.25)
    #expect(!blocked.isStuck)
    #expect(blocked.extraTasks(TaskSpeed(model: "m", percentPerHour: 0.4)) == 2)
    // 照现在的速度也会先被卡住时，预测停在卡住的位置。
    let stuck = pace(used: 70, speed: 10, record: 12, limit: 15)
    #expect(stuck.isStuck)
    #expect(stuck.projectedPercent == 85)
    #expect(stuck.expectedPerHour == 2.5)
    #expect(stuck.verdict == .hard)
    #expect(stuck.exhaustsAt == nil)
    #expect(stuck.extraTasks(TaskSpeed(model: "m", percentPerHour: 0.4)) == 0)

    // 其他窗口够用时不受影响，额度预测和测算算出同一个用完时间。
    let free = pace(used: 70, speed: 10, record: 12, limit: 40)
    #expect(free.expectedPerHour == 10)
    let forecast = QuotaForecaster.forecast(
        window: window("week", used: 70, resets: reset), samples: [], now: now, currentPerHour: free.expectedPerHour)
    #expect(forecast.exhaustsAt == localTime(14))
    #expect(forecast.exhaustsAt == free.exhaustsAt)
    #expect(forecast.projectedPercentAtReset == free.projectedPercent)

    #expect(pace(used: 70, speed: 2).verdict == .unknown)
    #expect(pace(used: 70, speed: 5, record: 6).verdict == .onTime)
    let early = pace(used: 70, speed: 10, record: 6)
    #expect(early.verdict == .early)
    #expect(early.exhaustsAt == localTime(14))
    #expect(early.multiplier == 0.5)
    #expect(pace(used: 70, speed: 0, record: 6).multiplier == nil)
    #expect(pace(used: 70, speed: 0.001, record: 6).multiplier == nil)
}

@Test func calibratesWithTheMostReliablePeriod() {
    let lastReset = reset.addingTimeInterval(-QuotaWindow.weekDuration)
    let samples = [
        reading(lastReset.addingTimeInterval(-20 * hour), 60, resets: lastReset),
        reading(lastReset.addingTimeInterval(-hour), 80, resets: lastReset), reading(now, 5, resets: reset),
    ]
    let current = { (used: Double) in window("week", used: used, resets: reset) }
    let calibrate = { PacePlanner.calibration(window: current($0), takenAt: now, samples: samples) }
    #expect(calibrate(30)?.percent == 30)
    #expect(calibrate(30)?.interval == DateInterval(start: lastReset, end: now))
    #expect(calibrate(5)?.percent == 80)
    #expect(calibrate(5)?.interval.end == lastReset.addingTimeInterval(-hour))
    #expect(PacePlanner.calibration(window: current(2), takenAt: now, samples: []) == nil)
}

@Test func calibrationStopsWhenQuotaIsFull() {
    let old = localTime(10)
    let samples = [reading(localTime(8), 100, resets: old), reading(localTime(9), 100, resets: old)]
    let result = PacePlanner.calibration(window: window("week", used: 1, resets: reset), takenAt: now, samples: samples)
    #expect(result?.interval.end == localTime(8))
}

@Test func findsFastestStretch() {
    let costs: [Double] = [1, 9, 8, 0, 2, 5]
    var points = costs.enumerated().map { spend(localTime($0.offset), $0.element) }
    points.append(spend(localTime(5), 100, "claude-fable-5-2"))
    points.append(spend(localTime(5), 700, "gpt-6.3-astra"))
    let all = window("week", used: 0, resets: nil)
    let haiku = window("week:haiku", used: 0, resets: nil, family: .haiku)
    let opus = PacePlanner.peak(
        hourly: points, window: window("week:opus", used: 0, resets: nil, family: .opus), duration: 2 * hour)
    #expect(opus == PacePlanner.Peak(costPerHour: 8.5, start: localTime(1), duration: 2 * hour))
    #expect(PacePlanner.peak(hourly: points, window: all, duration: hour)?.costPerHour == 105)
    #expect(PacePlanner.peak(hourly: points, window: all, duration: 9 * hour) == nil)
    #expect(PacePlanner.peak(hourly: points, window: haiku, duration: hour) == nil)
}

@Test func averagesCostPerTask() {
    let busy = (0..<24).map {
        ConcurrencyPoint(start: localTime(1, $0 * 2), model: "claude-opus-5-6", agents: 2)
    }
    let rare = ConcurrencyPoint(start: localTime(1), model: "claude-haiku-5-5", agents: 1)
    let costs = PacePlanner.taskCosts(
        points: [spend(localTime(1), 60), spend(localTime(2), 20), spend(localTime(1), 5, "claude-haiku-5-5")],
        concurrency: busy + [rare], bucket: .tenMinutes)
    #expect(costs.keys.sorted() == ["claude-opus-5-6"])
    #expect(abs((costs["claude-opus-5-6"] ?? 0) - 10) < 1e-9)
}

@Test func otherWindowsLimitUsage() {
    let week = window("week", used: 60, resets: reset)
    let fable = window("week:fable", used: 10, resets: reset, family: .fable)
    let session = window(used: 80, resets: localTime(13))
    let costs = ["week": 60.0, "week:fable": 20, "session": 6]
    let limit = { (target: QuotaWindow, windows: [QuotaWindow]) in
        PacePlanner.limit(for: target, windows: windows, costPerPercent: costs, now: now)
    }
    // 本段还剩 20%，13:00 之后再有一个完整的 5 小时窗口。
    #expect(limit(week, [session, week, fable])?.percent == 12)
    #expect(limit(week, [session, week, fable])?.windowID == "session")
    // Fable 同时受 5 小时窗口（36%）和本周总额度（120%）限制。
    #expect(limit(fable, [session, week, fable])?.percent == 36)
    #expect(limit(session, [session, week, fable])?.percent == 400)
    #expect(limit(week, [week, fable]) == nil)
    let idle = window(used: 0, resets: nil)
    #expect(limit(week, [idle, week])?.percent == 20)
}

@Test func estimatesPastWeeksFromLocalRecords() {
    let week = QuotaWindow.weekDuration
    let start = reset.addingTimeInterval(-week)
    let hourly = [
        spend(start.addingTimeInterval(-2 * week - hour), 1), spend(start.addingTimeInterval(-2 * week + hour), 900),
        spend(start.addingTimeInterval(-week - hour), 300, "claude-fable-5-2"),
        spend(start.addingTimeInterval(-week + hour), 9_000), spend(start.addingTimeInterval(hour), 100),
    ]
    let estimate = { (id: String, readings: [QuotaSample]) in
        PacePlanner.pastCycles(
            window: window(id, used: 50, resets: reset, family: id == "week:fable" ? .fable : nil), hourly: hourly,
            costPerPercent: 60, readings: readings)
    }
    let all = FinishedCycle.all(in: estimate("week", []), now: now)
    #expect(all.map(\.percent) == [20, 100])
    #expect(all.map(\.resetsAt) == [start.addingTimeInterval(-week), start])
    #expect(estimate("week", []).allSatisfy { $0.source == .estimated && $0.at < start })
    // 最后一次使用之后保持不变，直到重置。
    #expect(estimate("week", []).last?.at == start.addingTimeInterval(-1))
    // 只看某个系列时，没用过的周期算 0。
    #expect(FinishedCycle.all(in: estimate("week:fable", []), now: now).map(\.percent) == [5, 0])
    // 有官方读数后不再估算。
    let known = reading(start.addingTimeInterval(-week + 2 * hour), 70, resets: start)
    #expect(estimate("week", [known]).last?.at == known.at)
    #expect(estimate("week", [known]).last?.usedPercent == 70)
    #expect(estimate("session", []).isEmpty)
}
