import Contracts
import Fixtures
import Foundation
import Testing

@testable import OverviewUI

private let now = Fixtures.now
private let hour: TimeInterval = 3_600
private let reset = now.addingTimeInterval(2 * hour)

private func sample(
    _ offset: TimeInterval, _ percent: Double, reset date: Date? = reset,
    source: QuotaSample.Source = .official
) -> QuotaSample {
    QuotaSample(
        windowID: "session", at: now.addingTimeInterval(offset), usedPercent: percent, resetsAt: date, source: source)
}

private func window(_ used: Double, id: String = "session", resetsAt: Date? = reset) -> QuotaWindow {
    QuotaWindow(
        id: id, title: id, usedPercent: used, resetsAt: resetsAt, duration: QuotaWindow.sessionDuration)
}

private func forecast(
    _ id: String = "session", level: QuotaLevel = .comfortable, projected: Double? = nil, exhausts: Date? = nil
) -> QuotaForecast {
    QuotaForecast(
        windowID: id, level: level, percentPerHour: nil, projectedPercentAtReset: projected, exhaustsAt: exhausts,
        evenPacePercent: nil)
}

@Test func periodsSplitOnlyBeyondTolerance() {
    let samples = [
        sample(-300, 10), sample(-200, 11, reset: reset.addingTimeInterval(200)),
        sample(-100, 1, reset: reset.addingTimeInterval(5 * hour)),
    ]
    #expect(TrendMath.periods(samples).map(\.count) == [2, 1])
}

@Test func segmentsJoinSourcesButNotPeriods() {
    let samples = [
        sample(-400, 10, source: .estimated), sample(-300, 20), sample(-200, 30),
        sample(-100, 1, reset: reset.addingTimeInterval(5 * hour)),
    ]
    let segments = TrendMath.segments(samples)
    #expect(segments.map { $0.samples.map(\.usedPercent) } == [[10], [10, 20, 30], [1]])
    #expect(segments.map(\.source) == [.estimated, .official, .official])
}

@Test func thinningKeepsEndsAndPeak() {
    var samples = (0..<1_000).map { sample(Double($0) - 1_000, Double($0 % 50)) }
    samples[500].usedPercent = 99
    let thinned = TrendMath.thinned(samples, bucket: 100)
    #expect(thinned.count < 20)
    #expect(thinned.first == samples.first)
    #expect(thinned.last == samples.last)
    #expect(thinned.contains(samples[500]))
}

@Test func resetLinesOnlyAtPeriodChanges() {
    let old = now.addingTimeInterval(-hour)
    let samples = [sample(-2 * hour, 50, reset: old), sample(-1_800, 2), sample(-900, 3)]
    #expect(TrendMath.resets(samples, in: now.addingTimeInterval(-86_400)...now) == [old])
}

@Test func projectionStopsAtFull() {
    let projection = TrendMath.projection(window: window(50), forecast: forecast(projected: 150), now: now)
    #expect(projection?.toPercent == 100)
    #expect(projection?.to == now.addingTimeInterval(hour))
    #expect(projection?.exhausts == true)
    let calm = TrendMath.projection(window: window(50), forecast: forecast(projected: 84), now: now)
    #expect(calm?.to == reset)
    #expect(calm?.exhausts == false)
    #expect(TrendMath.projection(window: window(100), forecast: forecast(projected: 120), now: now) == nil)
}

@Test func cycleDataDropsPreviousPeriod() {
    let history = [sample(-4 * hour, 90, reset: now.addingTimeInterval(-3.5 * hour)), sample(-hour, 20)]
    let data = TrendMath.data(range: .cycle, window: window(20), history: history, forecast: nil, now: now)
    #expect(data?.samples.map(\.usedPercent) == [20])
    #expect(data?.domain.upperBound == reset)
    let notStarted = window(0, resetsAt: nil)
    #expect(TrendMath.data(range: .cycle, window: notStarted, history: [], forecast: nil, now: now) == nil)
}

@Test func dayRangeReachesTheNextReset() {
    let old = now.addingTimeInterval(-3 * hour)
    let history = [sample(-5 * hour, 60, reset: old), sample(-600, 19)]
    let near = TrendMath.data(
        range: .day, window: window(20), history: history, forecast: forecast(projected: 40), now: now)
    #expect(near?.domain == now.addingTimeInterval(-24 * hour)...reset)
    #expect(near?.resets == [old])
    #expect(near?.projection?.toPercent == 40)
    #expect(near?.target?.fromPercent == 19)
    let far = now.addingTimeInterval(50 * hour)
    let week = TrendMath.data(
        range: .day, window: window(20, resetsAt: far), history: [], forecast: forecast(projected: 40), now: now)
    #expect(week?.domain.upperBound == now)
    #expect(week?.showsFuture == false)
    #expect(week?.projection == nil)
}

@Test func projectionStartsAtLastReading() {
    let data = TrendMath.data(
        range: .cycle, window: window(20), history: [sample(-600, 19)], forecast: forecast(projected: 40), now: now)
    #expect(data?.projection?.from == now.addingTimeInterval(-600))
    #expect(data?.projection?.fromPercent == 19)
    #expect(data?.target?.fromPercent == 19)
    #expect(data?.target?.to == reset)
    #expect(data?.target?.toPercent == 100)
}

@Test func axisLimitsAndNearest() {
    #expect(TrendMath.yMax([20, 80]) == 100)
    #expect(TrendMath.yMax([104]) == 110)
    let samples = [sample(-100, 1), sample(-10, 2)]
    #expect(TrendMath.nearest(samples, to: now)?.usedPercent == 2)
    #expect(TrendMath.nearest(samples, to: now.addingTimeInterval(-90))?.usedPercent == 1)
    #expect(TrendMath.nearest([], to: now) == nil)
    #expect(TrendMath.tableRows(samples, limit: 1).map(\.usedPercent) == [2])
}

@Test func ticksStayInsideAndSparse() {
    for span in [5 * hour, 24 * hour, 7 * 24 * hour, 30 * 24 * hour] {
        let domain = now.addingTimeInterval(-span)...now
        let ticks = AxisMath.ticks(domain, maxCount: 8)
        #expect(!ticks.isEmpty)
        #expect(ticks.count <= 9)
        #expect(ticks.allSatisfy { domain.contains($0.date) })
    }
}

@Test func overlappingLabelsMoveApart() {
    let labels = [PlacedLabel(x: 100, y: 10, width: 60), PlacedLabel(x: 110, y: 12, width: 30)]
    #expect(AxisMath.separated(labels, gap: 15, bottom: 200).map(\.y) == [10, 25])
}

@Test func predictionTexts() {
    let text = { (item: QuotaWindow, value: QuotaForecast?) in
        OverviewText.prediction(item, value, now: now).joined(separator: "，")
    }
    let early = forecast(exhausts: now.addingTimeInterval(hour))
    #expect(text(window(80), early).hasSuffix("用完，比重置早 1 小时"))
    #expect(text(window(40), forecast(projected: 84)) == "照现在的速度，重置时约 84%")
    #expect(text(window(80), forecast(projected: 101)) == "照现在的速度，重置前刚好用完")
    var idle = forecast(projected: 98)
    idle.percentPerHour = 0
    #expect(text(window(98), idle) == "差不多用完了")
    #expect(text(window(100), nil) == "已用完，等待重置")
    #expect(text(window(3), nil) == "再过几分钟就能给出预测")
    #expect(text(window(0, resetsAt: nil), nil) == "还没开始使用")
}

@Test func startsWithTheFirstVendorThatHasReadings() {
    #expect(VendorText.defaultVendor(OverviewState()) == .claude)
    var state = Fixtures.overview
    #expect(VendorText.defaultVendor(state) == .claude)
    state.quotas[.claude] = VendorQuota(phase: .failed(UserFacingError(title: "没有找到 Claude Code", suggestion: "先安装")))
    #expect(VendorText.defaultVendor(state) == .gpt)
}

@Test func vendorCardsAnswerForEveryVendor() throws {
    let state = Fixtures.overview
    let answers = AIVendor.withQuota.flatMap { state.windows($0).filter(\.isPrimary) }
        .map { VendorText.answer($0, state: state).title }
    #expect(answers == ["加快就能用完", "照现在用不完", "会提前用完"])
    var unknown = state
    unknown.paces = [:]
    let gpt = try #require(state.windows(.gpt).first)
    #expect(VendorText.answer(gpt, state: unknown).title == "刚开始，还算不准")
    unknown.now = try #require(gpt.resetsAt).addingTimeInterval(1)
    unknown.paces = state.paces
    #expect(VendorText.answer(gpt, state: unknown).title == "已重置，正在等待新读数")
}

@Test func warnsAboutOtherTightWindows() throws {
    var state = Fixtures.overview
    let notice = { (vendor: AIVendor) -> String? in
        let windows = state.windows(vendor)
        return windows.first(where: \.isPrimary).flatMap {
            VendorText.notice(besides: $0, windows: windows, state: state)
        }
    }
    #expect(notice(.claude) == "本周 · Fable：会提前用完，还剩 6%")
    #expect(notice(.gpt) == nil)
    #expect(notice(.gemini) == nil)
    let index = try #require(state.windows(.claude).firstIndex { $0.id == QuotaWindow.sessionID })
    state.quotas[.claude]?.snapshot?.windows[index].usedPercent = 100
    #expect(notice(.claude) == "5 小时窗口：已用完")
}

@Test func failureKeepsTheLastReading() {
    let failed = LoadPhase.failed(UserFacingError(title: "没有找到 Codex。", suggestion: "先安装 Codex"))
    let fresh = VendorQuota(phase: failed)
    #expect(VendorText.problem(fresh, now: now) == "没有找到 Codex。先安装 Codex")
    let stale = VendorQuota(
        snapshot: QuotaSnapshot(takenAt: now.addingTimeInterval(-1_200), windows: []), phase: failed)
    #expect(VendorText.problem(stale, now: now)?.hasSuffix("（现在显示的是20 分钟前的读数）") == true)
    #expect(VendorText.problem(VendorQuota(), now: now) == nil)
}

@Test func defaultWindowIsWeekThenTightest() {
    let windows = [window(90, id: "a"), window(40, id: "b"), window(60, id: "c")]
    let forecasts = ["b": forecast("b", level: .critical), "c": forecast("c", level: .critical)]
    #expect(OverviewText.defaultWindowID(windows, forecasts: forecasts) == "c")
    #expect(OverviewText.defaultWindowID(windows, forecasts: [:]) == "a")
    #expect(OverviewText.defaultWindowID([], forecasts: [:]) == nil)
    let week = window(10, id: QuotaWindow.weekID)
    #expect(OverviewText.defaultWindowID(windows + [week], forecasts: forecasts) == QuotaWindow.weekID)
}

private func pace(_ used: Double, speed: Double, record: Double? = 12) -> QuotaPace {
    QuotaPace(
        windowID: "session", usedPercent: used, measuredAt: now, resetsAt: reset, currentPerHour: speed,
        lookback: hour, costPerPercent: 12,
        record: record.map { PaceRecord(percentPerHour: $0, start: now.addingTimeInterval(-9 * hour), duration: hour) })
}

@Test func paceTilesAnswerTheQuestion() {
    let slow = PaceTile.tiles(pace(80, speed: 4), now: now)
    #expect(slow.map(\.value) == ["20%", "2 小时", "12%", "2.5 倍"])
    #expect(slow.map(\.label) == ["还剩额度", "距重置", "照现在会剩下", "用完要加快到"])
    #expect(slow[0].note == "约等价 $240")
    #expect(slow[3].note == "每小时 10%")
    let fast = PaceTile.tiles(pace(80, speed: 20), now: now)
    #expect(fast[2].note == "比重置早 1 小时")
    #expect(fast[3] == PaceTile(label: "撑到重置要放慢到", value: "0.5 倍", note: "每小时 10%"))
    #expect(PaceTile.tiles(pace(80, speed: 0), now: now)[3].note == "现在没有在用")
    #expect(PaceTile.tiles(pace(80, speed: 4), now: now, money: .cny(rate: 7))[0].note == "约等价 ¥1,680")
}

@Test func speedRowsCompareThreeSpeeds() {
    let rows = SpeedRow.rows(pace(80, speed: 4), now: now)
    #expect(rows.map(\.title) == ["现在", "用完需要", "你的最快"])
    #expect(rows.map(\.percentPerHour) == [4, 10, 12])
    #expect(rows[0].note == "最近 1 小时平均")
    #expect(rows[1].note == "现在的 2.5 倍")
    #expect(rows[2].note.hasSuffix("起 1 小时平均"))
    #expect(SpeedRow.rows(pace(80, speed: 4, record: nil), now: now).count == 2)
}

@Test func explainsMissingPace() {
    var state = OverviewState()
    state.now = now
    #expect(OverviewText.missingPace(window(100), state: state).title == "这份额度已经用完")
    #expect(OverviewText.missingPace(window(0, resetsAt: nil), state: state).title == "还没开始使用")
    #expect(OverviewText.missingPace(window(1), state: state).title == "正在计算")
    state.ingest = .ready(now)
    #expect(OverviewText.missingPace(window(1), state: state).title == "刚开始，还算不准")
}

@Test func comparisonWithYesterday() {
    #expect(OverviewText.comparison(today: 128, yesterday: 100) == "比昨天此时多 28%")
    #expect(OverviewText.comparison(today: 50, yesterday: 100) == "比昨天此时少 50%")
    #expect(OverviewText.comparison(today: 100, yesterday: 100) == "和昨天此时持平")
    #expect(OverviewText.comparison(today: 1, yesterday: 0) == nil)
    #expect(OverviewText.comparison(today: 1, yesterday: nil) == nil)
}

@Test func sharesMergeTail() {
    let usage = (1...7).map {
        ModelUsage(model: "m\($0)", totals: UsageTotals(costUSD: Double($0)), lastUsed: now)
    }
    let shares = OverviewText.shares(usage, catalog: Fixtures.catalog)
    #expect(shares.map(\.id) == ["m7", "m6", "m5", "m4", "__other__"])
    #expect(abs(shares.map(\.share).reduce(0, +) - 1) < 0.000_1)
    #expect(OverviewText.shares([], catalog: Fixtures.catalog).isEmpty)
}

@Test func sharesGroupByVendorWhenSeveralAreUsed() {
    let usage = [("gemini-4-neon", 1.0), ("claude-opus-5-6", 2), ("gpt-6.3-astra", 4), ("claude-sonnet-5-6", 1)].map {
        ModelUsage(model: $0.0, totals: UsageTotals(costUSD: $0.1), lastUsed: now)
    }
    let shares = OverviewText.shares(usage, catalog: Fixtures.catalog)
    #expect(shares.map(\.model.displayName) == ["Claude", "GPT", "Gemini"])
    #expect(shares.map(\.share) == [0.375, 0.5, 0.125])
}

@Test func busyModelsAndAttention() {
    let models = OverviewText.busyModels(Fixtures.running.busyByModel, catalog: Fixtures.catalog)
    #expect(models.first?.count == 2)
    #expect(OverviewText.attention(Fixtures.running.agents) == "1 个等你处理 · 1 个长时间没有输出")
    #expect(OverviewText.attention([]) == nil)
}

@Test func columnsAvoidLonelyItem() {
    let columns = { (items: Int, width: Double) in
        OverviewText.columnCount(items: items, width: width, minWidth: 220, gap: 16)
    }
    #expect(columns(3, 712) == 3)
    #expect(columns(4, 712) == 2)
    #expect(columns(4, 1_100) == 4)
    #expect(columns(2, 300) == 1)
}

@Test func listsHowMuchPastCyclesUsed() throws {
    let state = Fixtures.overview
    let week = try #require(state.windows(.claude).first { $0.isPrimary })
    let text = OverviewText.pastCycles(week, samples: state.history[week.id] ?? [], now: state.now, limit: 2)
    // 日期和百分比中间不会换行。
    #expect(text?.contains("1\u{2060}2\u{2060}月") == true)
    let plain = text?.filter { $0 != "\u{2060}" }
    #expect(plain?.hasPrefix("前几次重置时约用到：") == true)
    #expect(plain?.hasSuffix(" 39%") == true)
    #expect(plain?.components(separatedBy: " · ").count == 2)
    #expect(OverviewText.pastCycles(week, samples: [], now: state.now) == nil)
}

@Test func exhaustedModelPointsToOtherModels() throws {
    var state = Fixtures.overview
    var fable = try #require(state.windows(.claude).first { $0.family == .fable })
    fable.usedPercent = 100
    #expect(OverviewText.missingPace(fable, state: state).details.last == "其他模型还能用：本周 · 全部模型还剩 23%")
    state.quotas[.claude]?.snapshot?.windows.removeAll(where: \.isPrimary)
    #expect(OverviewText.missingPace(fable, state: state).details.count == 1)
}

@Test func blockedPaceShowsTheReachableGoal() throws {
    var pace = try #require(Fixtures.paces[QuotaWindow.weekID])
    pace.limit?.percent = 12
    let tile = try #require(PaceTile.tiles(pace, now: Fixtures.now).last)
    #expect(tile == PaceTile(label: "最多能用到", value: "89%", note: "5 小时窗口会先用完"))
    #expect(SpeedRow.rows(pace, now: Fixtures.now)[1].title == "用到 89%")
    pace.currentPerHour = 0
    #expect(PaceTile.tiles(pace, now: Fixtures.now).last == tile)
    pace.currentPerHour = 10
    #expect(SpeedRow.rows(pace, now: Fixtures.now)[1].note == "现在的速度已经够")
}

@Test func idleAndAlmostUsedUpTile() {
    #expect(PaceTile.tiles(pace(98, speed: 0), now: now)[3].note == "现在没有在用")
    #expect(PaceTile.tiles(pace(80, speed: 10), now: now)[3].note == "和现在差不多")
}

@Test func waitsForNewReadingAfterReset() {
    var state = OverviewState()
    state.now = now
    state.ingest = .ready(now)
    let ended = window(100, resetsAt: now.addingTimeInterval(-60))
    #expect(OverviewText.missingPace(ended, state: state).title == "已重置，正在等待新读数")
    #expect(OverviewText.prediction(ended, nil, now: now) == ["正在等待新读数"])
    #expect(OverviewText.resetLine(ended, now: now).count == 1)
    #expect(OverviewText.resetLine(ended, now: now).first?.hasSuffix(" 已重置") == true)
}

@Test func tableKeepsOfficialReadingAtSameMoment() {
    let rows = TrendMath.tableRows([
        sample(-60, 10, source: .estimated), sample(0, 20, source: .estimated), sample(0, 20),
    ])
    #expect(rows.map(\.source) == [.official, .estimated])
}

@Test func lapsedPlanReplacesTheForecast() throws {
    var state = Fixtures.overview
    let primary = state.windows(.gemini).first(where: \.isPrimary)
    let window = try #require(primary)
    state.quotas[.gemini]?.snapshot?.lacksPaidPlan = true
    let text = OverviewText.missingPace(window, state: state)
    #expect(text.title == LapsedPlanText.title && text.details == [LapsedPlanText.advice])
}
