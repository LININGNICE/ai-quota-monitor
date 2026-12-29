import Contracts
import Fixtures
import Foundation
import Testing

@testable import ClaudeUsageMonitor

@MainActor
@Test func quotaRefreshStoresReadingAndKeepsItAfterFailure() async throws {
    let harness = try Harness()
    harness.setWeek(40)
    await harness.model.refreshQuota()
    #expect(harness.model.overview.windows(.claude).first?.usedPercent == 40)
    #expect(harness.model.overview.quota(.claude).phase == .idle)
    #expect(harness.model.overview.forecasts[QuotaWindow.weekID] != nil)
    #expect(await harness.history.snapshots.count == 1)

    let failure = UserFacingError(title: "没登录", suggestion: "先登录")
    harness.quotas[.claude] = .failure(failure)
    await harness.model.refreshQuota()
    #expect(harness.model.overview.quota(.claude).phase == .failed(failure))
    #expect(harness.model.overview.windows(.claude).first?.usedPercent == 40)
}

@MainActor
@Test func oneFailingVendorLeavesTheOthersAlone() async throws {
    let harness = try Harness()
    harness.setWeek(21, of: .gpt)
    harness.setWeek(63, of: .gemini)
    await harness.model.refreshQuota()
    let overview = harness.model.overview
    #expect(overview.quota(.claude) == VendorQuota(phase: .failed(Harness.missing)))
    #expect(overview.windows.map(\.id) == ["gpt:week", "gemini:week"])
    #expect(overview.windows.map(\.usedPercent) == [21, 63])
    #expect(overview.quota(.gpt).phase == .idle)
    #expect(!overview.isLoadingQuota)
}

@MainActor
@Test func alertsNameTheVendor() async throws {
    let harness = try Harness()
    for percent in [70.0, 91] {
        for vendor in [AIVendor.gpt, .gemini] { harness.setWeek(percent, of: vendor) }
        await harness.model.refreshQuota()
    }
    let titles = harness.notifier.alerts.filter { $0.kind == .threshold(90) }.map(\.title)
    #expect(titles.count == 2)
    #expect(titles.contains { $0.contains("GPT") })
    #expect(titles.contains { $0.contains("Gemini") })
}

@MainActor
@Test func lapsedPlanIsNeitherMeasuredNorAlerted() async throws {
    let harness = try Harness()
    harness.setWeek(70, of: .gemini, lapsed: false)
    await harness.model.refreshQuota()
    #expect(harness.model.overview.forecasts["gemini:week"] != nil)

    harness.setWeek(95, of: .gemini, lapsed: true)
    await harness.model.refreshQuota()
    #expect(harness.model.overview.hasLapsedPlan(.gemini))
    #expect(harness.model.overview.forecasts["gemini:week"] == nil)
    #expect(harness.model.overview.paces["gemini:week"] == nil)
    #expect(harness.notifier.alerts.isEmpty)

    // 续费以后自动恢复。
    harness.setWeek(96, of: .gemini, lapsed: false)
    await harness.model.refreshQuota()
    #expect(!harness.model.overview.hasLapsedPlan(.gemini))
    #expect(harness.model.overview.forecasts["gemini:week"] != nil)
    #expect(harness.notifier.alerts.contains { $0.kind == .threshold(90) })
}

@MainActor
@Test func measuresEachVendorWithItsOwnUsage() async throws {
    // 每家每小时花费不同：Claude 6 美元，GPT 2 美元。
    let now = Date()
    let points = (0..<40).flatMap { hour in
        [("claude-opus-5-6", 6.0), ("gpt-6.3-astra", 2.0)].map {
            UsagePoint(
                start: now.addingTimeInterval(-Double(hour) * 3_600 - 600), model: $0.0, tokens: .zero, costUSD: $0.1,
                requests: 1)
        }
    }
    let harness = try Harness(points: points)
    for vendor in [AIVendor.claude, .gpt] {
        harness.setWeek(40, of: vendor, resetAt: now.addingTimeInterval(72 * 3_600))
    }
    await harness.model.refreshUsage()
    await harness.model.refreshQuota()
    let paces = harness.model.overview.paces
    #expect(abs((paces["week"]?.costPerPercent ?? 0) - 6) < 0.01)
    #expect(abs((paces["gpt:week"]?.costPerPercent ?? 0) - 2) < 0.01)
}

@MainActor
@Test func historyIncludesReadingsFromSessionLogs() async throws {
    let now = Date()
    let reset = now.addingTimeInterval(48 * 3_600)
    let readings = [(-30.0, 10.0, reset), (-200, 55, reset.addingTimeInterval(-7 * 86_400))].map {
        QuotaSample(
            windowID: "gpt:week", at: now.addingTimeInterval($0.0 * 3_600), usedPercent: $0.1, resetsAt: $0.2,
            source: .official)
    }
    let harness = try Harness(readings: readings)
    harness.setWeek(21, of: .gpt, resetAt: reset)
    await harness.model.refreshUsage()
    await harness.model.refreshQuota()
    let samples = harness.model.overview.history["gpt:week"] ?? []
    #expect(samples.filter { $0.source == .official }.map(\.usedPercent) == [55, 10, 21])
}

@MainActor
@Test func alertsOncePerThresholdAndPeriod() async throws {
    let harness = try Harness()
    for percent in [70.0, 76, 77, 91, 100, 100] {
        harness.setWeek(percent)
        await harness.model.refreshQuota()
    }
    let thresholds = harness.notifier.alerts.map(\.kind).filter { $0 != .willExhaust }
    #expect(thresholds == [.threshold(75), .threshold(90), .threshold(100)])
}

@MainActor
@Test func firstReadingNeverAlerts() async throws {
    let harness = try Harness()
    for _ in 0..<2 {
        harness.setWeek(80)
        await harness.model.refreshQuota()
    }
    #expect(harness.notifier.alerts.isEmpty)
}

/// 最近 40 小时每小时花 6 美元，30 小时前有 5 小时花 40 美元；最近 15 分钟的花费可以另外指定。
private func steadyPoints(now: Date = Date(), latestQuarter: Double = 1.5) -> [UsagePoint] {
    let point = { (secondsAgo: Double, cost: Double) in
        UsagePoint(
            start: now.addingTimeInterval(-secondsAgo), model: "claude-opus-5-6", tokens: .zero, costUSD: cost,
            requests: 1)
    }
    let earlier = (1..<40).map { point(Double($0) * 3_600 + 600, (30..<35).contains($0) ? 40 : 6) }
    return earlier + [1_350, 2_250, 3_150].map { point($0, 1.5) } + [point(450, latestQuarter)]
}

@MainActor
@Test func measuresWhetherQuotaCanBeUsedUp() async throws {
    let harness = try Harness(points: steadyPoints())
    harness.setWeek(41, resetAt: Date().addingTimeInterval(5 * 3_600))
    await harness.model.refreshUsage()
    await harness.model.refreshQuota()
    let pace = try #require(harness.model.overview.paces[QuotaWindow.weekID])
    // 本周花了 35 × 6 + 5 × 40 = 410 美元，用掉 41%，所以每 1% 约合 10 美元。
    #expect(abs(pace.costPerPercent - 10) < 0.01)
    #expect(abs(pace.currentPerHour - 0.6) < 0.01)
    #expect(abs(pace.neededPerHour - 11.8) < 0.01)
    #expect(abs((pace.record?.percentPerHour ?? 0) - 4) < 0.01)
    #expect(pace.verdict == .hard)
    // 总览卡片、预测和测算用同一个速度。
    let forecast = harness.model.overview.forecasts[QuotaWindow.weekID]
    #expect(abs((forecast?.projectedPercentAtReset ?? 0) - pace.projectedPercent) < 0.01)
    #expect(forecast?.level == .comfortable)
}

@MainActor
@Test func speedUpShowsWithinMinutes() async throws {
    // 刚提速：最近 15 分钟花了 40 美元，照这样会提前用完；按最近 1 小时平均还差得远。
    let harness = try Harness(points: steadyPoints(latestQuarter: 40))
    harness.setWeek(41, resetAt: Date().addingTimeInterval(5 * 3_600))
    await harness.model.refreshUsage()
    await harness.model.refreshQuota()
    let pace = try #require(harness.model.overview.paces[QuotaWindow.weekID])
    #expect(pace.lookback == 900)
    #expect(abs(pace.currentPerHour - 160 / pace.costPerPercent) < 0.01)
    #expect(pace.verdict == .early)
}

@MainActor
@Test func historyIncludesPastWeeks() async throws {
    // 每小时 1 美元，持续 20 天：本周 41 小时用掉 41%，所以每 1% 约合 1 美元，以往每周都到顶。
    let now = Date()
    let points = (0..<480).map { hour in
        UsagePoint(
            start: now.addingTimeInterval(-Double(hour) * 3_600 - 600), model: "claude-opus-5-6", tokens: .zero,
            costUSD: hour < 41 ? 1 : 0.5, requests: 1)
    }
    let harness = try Harness(points: points)
    harness.setWeek(41, resetAt: now.addingTimeInterval(127 * 3_600))
    await harness.model.refreshUsage()
    await harness.model.refreshQuota()
    let samples = harness.model.overview.history[QuotaWindow.weekID] ?? []
    let past = FinishedCycle.all(in: samples, now: now)
    #expect(past.count == 2)
    #expect(past.allSatisfy { abs($0.percent - 84) < 1 })
    #expect(samples == samples.sorted { $0.at < $1.at })
}

@MainActor
@Test func firstReadingOnlyRecordsLeftover() async throws {
    let harness = try Harness(points: steadyPoints())
    await harness.model.refreshUsage()
    let reset = Date().addingTimeInterval(5 * 3_600)
    for percent in [40.0, 41, 42] {
        harness.setWeek(percent, resetAt: reset)
        await harness.model.refreshQuota()
    }
    // 第一次读取只记下，不打扰。
    #expect(harness.notifier.alerts.isEmpty)
}

@MainActor
@Test func leftoverReminderWaitsForIndex() async throws {
    let harness = try Harness(points: steadyPoints())
    let reset = Date().addingTimeInterval(23 * 3_600)
    harness.setWeek(40, resetAt: reset.addingTimeInterval(20 * 3_600))
    await harness.model.refreshQuota()
    harness.setWeek(41, resetAt: reset)
    await harness.model.refreshQuota()
    #expect(harness.notifier.alerts.isEmpty)
    await harness.model.refreshUsage()
    await harness.model.refreshQuota()
    #expect(harness.notifier.alerts.map(\.kind) == [.leftover])
}

@MainActor
@Test func usageRefreshLoadsToday() async throws {
    let harness = try Harness()
    await harness.model.refreshUsage()
    #expect(harness.model.overview.today?.requests == 7)
    #expect(harness.model.overview.yesterdaySameTime != nil)
    guard case .ready = harness.model.trends.ingest else {
        Issue.record("用量读取完成后应当是就绪状态")
        return
    }
}

@MainActor
@Test func trendsQueryFiltersModels() async throws {
    let harness = try Harness()
    await harness.model.refreshUsage()
    var query = harness.model.trends.query
    query.models = ["claude-opus-5-6"]
    harness.model.trends.query = query
    await harness.model.loadTrends()
    #expect(await harness.usage.requestedModels == ["claude-opus-5-6"])
    #expect(harness.model.trends.totals.requests == 7)
    #expect(harness.model.trends.isLoading == false)
    #expect(Set(harness.model.trends.availableModels.map(\.id)) == Set(Fixtures.models.usage.map(\.model)))
}

@MainActor
@Test func trendsQueryFiltersOneVendor() async throws {
    let harness = try Harness()
    await harness.model.refreshUsage()
    harness.model.trends.query = TrendsQuery(vendor: .gpt)
    await harness.model.loadTrends()
    #expect(await harness.usage.requestedModels == ["gpt-6.3-astra", "gpt-6.2-sol"])
    harness.model.trends.query = TrendsQuery(vendor: .gpt, models: ["gpt-6.2-sol"])
    await harness.model.loadTrends()
    #expect(await harness.usage.requestedModels == ["gpt-6.2-sol"])
}

@MainActor
@Test func runningSnapshotFeedsAllPages() async throws {
    let harness = try Harness()
    await harness.model.refreshRunning()
    #expect(harness.model.overview.running == Fixtures.running)
    #expect(harness.model.running.snapshot == Fixtures.running)
    #expect(harness.model.models.busyByModel == Fixtures.running.busyByModel)
}

@MainActor
@Test func runningPageCountsOnlyClaudeCode() async throws {
    let harness = try Harness()
    await harness.model.loadConcurrency()
    #expect(harness.model.running.concurrency.map(\.model) == ["claude-opus-5-6"])
}

@MainActor
@Test func defaultModelSwitchReportsFailure() throws {
    let harness = try Harness()
    harness.model.setDefaultModel("opus")
    #expect(harness.model.models.defaultModel?.value == "opus")
    #expect(harness.model.models.switchPhase == .idle)
    let failure = UserFacingError(title: "设置文件格式不对", suggestion: "先修好它")
    harness.defaultModel.failure = failure
    harness.model.setDefaultModel("haiku")
    #expect(harness.model.models.switchPhase == .failed(failure))
    #expect(harness.model.models.defaultModel?.value == "opus")
}

@MainActor
@Test func highlightsPreferredOrTightestWindow() {
    var state = OverviewState()
    #expect(state.highlightedWindow(preferredID: "") == nil)
    let windows = [("session", 60.0), ("week", 50.0)].map {
        QuotaWindow(id: $0.0, title: $0.0, usedPercent: $0.1, resetsAt: nil, duration: 1)
    }
    state.quotas[.claude] = VendorQuota(snapshot: QuotaSnapshot(takenAt: Date(), windows: windows))
    #expect(state.highlightedWindow(preferredID: "")?.id == "session")
    #expect(state.highlightedWindow(preferredID: "week")?.id == "week")
    #expect(state.highlightedWindow(preferredID: "已经没有的窗口")?.id == "session")
    state.forecasts["week"] = QuotaForecast(
        windowID: "week", level: .critical, percentPerHour: nil, projectedPercentAtReset: nil, exhaustsAt: nil,
        evenPacePercent: nil)
    #expect(state.highlightedWindow(preferredID: "")?.id == "week")
}

@MainActor
@Test func menuBarComparesVendorsAndSkipsStaleReadings() {
    var state = Fixtures.overview
    let tightest = state.highlightedWindow(preferredID: "")
    #expect(tightest?.id == "week:fable")
    #expect(tightest?.shortName == "Fable")
    #expect(state.highlightedWindow(preferredID: "gpt:week")?.shortName == "GPT")
    state.quotas[.claude] = nil
    #expect(state.highlightedWindow(preferredID: "")?.shortName == "Gemini")
    // Gemini 的读数过期以后，看还有效的 GPT。
    state.now = Fixtures.now.addingTimeInterval(3 * 86_400)
    state.quotas[.gemini]?.snapshot?.windows.removeAll { !$0.isPrimary }
    #expect(state.highlightedWindow(preferredID: "")?.shortName == "GPT")
}

@MainActor
@Test func menuBarSkipsLapsedPlan() {
    var state = Fixtures.overview
    state.quotas[.claude] = nil
    #expect(state.highlightedWindow(preferredID: "")?.shortName == "Gemini")
    state.quotas[.gemini]?.snapshot?.lacksPaidPlan = true
    #expect(state.highlightedWindow(preferredID: "")?.shortName == "GPT")
    // 用户自己指定的照旧显示。
    #expect(state.highlightedWindow(preferredID: "gemini:week")?.shortName == "Gemini")
}
