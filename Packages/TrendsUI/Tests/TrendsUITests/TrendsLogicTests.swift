import Contracts
import DesignKit
import Foundation
import Testing

@testable import TrendsUI

private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
    return calendar
}

/// 2026-12-20 00:00 UTC，周日。
private let base = Date(timeIntervalSince1970: 1_797_724_800)
private let hour: TimeInterval = 3_600
private let day: TimeInterval = 86_400

private func model(_ id: String, _ family: ModelFamily, _ generation: Int) -> ModelInfo {
    ModelInfo(id: id, displayName: id, family: family, generation: generation, price: nil)
}

private func point(_ offset: TimeInterval, _ model: String, cost: Double) -> UsagePoint {
    UsagePoint(start: base.addingTimeInterval(offset), model: model, tokens: .zero, costUSD: cost, requests: 1)
}

private func row(_ id: String, cost: Double) -> BreakdownRow {
    BreakdownRow(id: id, title: id, totals: UsageTotals(costUSD: cost), costByModel: [:], lastUsed: base)
}

@Test func filterToggling() {
    let all = ["a", "b", "c"]
    #expect(ModelFilter.toggle("a", selected: nil, available: all) == ["a"])
    #expect(ModelFilter.toggle("b", selected: ["a"], available: all) == ["a", "b"])
    #expect(ModelFilter.toggle("a", selected: ["a"], available: all) == nil)
    #expect(ModelFilter.toggle("c", selected: ["a", "b"], available: all) == nil)
    #expect(ModelFilter.toggle("a", selected: ["a", "b"], available: all) == ["b"])
}

@Test func seriesOrderAndLegacyMerge() {
    let series = TrendsSeries.make(models: [
        model("haiku", .haiku, 0), model("opusOld", .opus, 2), model("opus1", .opus, 1), model("opus0", .opus, 0),
        model("fable", .fable, 0), model("sonnetOld", .sonnet, 3),
    ])
    #expect(series.map(\.id) == ["fable", "opus0", "opus1", "haiku", TrendsSeries.legacyID])
    #expect(series.last?.memberIDs == ["opusOld", "sonnetOld"])
    #expect(TrendsSeries.make(models: [model("a", .opus, 0)]).count == 1)
}

@Test func groupsByVendorUntilOneIsChosen() {
    var state = TrendsState()
    state.availableModels = [
        model("gpt-6.3-astra", .astra, 0), model("claude-opus-5-6", .opus, 0), model("claude-old", .other, 2),
        model("antigravity:claude-opus-5-6", .gemini, 2),
    ]
    #expect(state.vendors == [.claude, .gpt, .gemini])
    #expect(state.showsVendors)
    let series = TrendsSeries.make(vendorsOf: state.availableModels)
    #expect(series.map(\.info.displayName) == ["Claude", "GPT", "Gemini"])
    #expect(series.first?.memberIDs == ["claude-opus-5-6", "claude-old"])
    state.query.vendor = .claude
    #expect(!state.showsVendors)
    state.query.vendor = nil
    state.availableModels = [model("claude-opus-5-6", .opus, 0)]
    #expect(!state.showsVendors)
    #expect(!state.offersVendors)
    // 换了时间范围以后，选中的一家没有用量，也要能看到它并改回「全部」。
    state.query.vendor = .gpt
    #expect(state.vendors == [.claude, .gpt])
    #expect(state.offersVendors)
    state.availableModels = []
    #expect(state.vendors == [.gpt])
    #expect(state.offersVendors)
}

@Test func savingsCompareWithNoCache() {
    #expect(TrendsText.savingsNote(UsageTotals(costUSD: 20, cacheSavingsUSD: 80)) == "比不用缓存省 80%")
    #expect(TrendsText.savingsNote(UsageTotals(costUSD: 20, cacheSavingsUSD: -1)) == nil)
}

@Test func slotsCoverWholeIntervalAndKeepGaps() {
    let interval = DateInterval(start: base, end: base.addingTimeInterval(2 * day + hour))
    let starts = ChartData.slotStarts(interval: interval, bucket: .day, calendar: calendar)
    #expect(starts == [0, 1, 2].map { base.addingTimeInterval(Double($0) * day) })
    let series = TrendsSeries.make(models: [model("a", .opus, 0), model("old", .opus, 2)])
    let slots = ChartData.slots(
        points: [point(hour, "a", cost: 2), point(2 * hour, "old", cost: 3), point(2 * day, "x", cost: 9)],
        series: series, starts: starts, bucket: .day, metric: .cost, calendar: calendar)
    #expect(slots.map(\.values) == [[2, 3], [0, 0], [0, 0]])
    let hours = ChartData.slotStarts(
        interval: DateInterval(start: base, end: base.addingTimeInterval(day)), bucket: .sixHours, calendar: calendar)
    #expect(hours.count == 4)
}

@Test func stackSegmentsSkipZeroAndMarkTop() {
    let segments = ChartData.segments([1, 0, 2, 0])
    #expect(segments.map(\.seriesIndex) == [0, 2])
    #expect(segments.map(\.bottom) == [0, 1])
    #expect(segments.map(\.top) == [1, 3])
    #expect(segments.map(\.isTop) == [false, true])
    #expect(ChartData.segments([0, 0]).isEmpty)
}

@Test func valueTicksAreRound() {
    #expect(TrendsAxis.valueTicks(maximum: 71, integral: false) == [0, 20, 40, 60, 80])
    #expect(TrendsAxis.valueTicks(maximum: 0, integral: false) == [0, 1])
    let yuan = MoneyStyle.cny(rate: 6.66)
    let labels = TrendsAxis.costTicks(maximum: 1_170, money: yuan).map {
        TrendsAxis.valueLabel($0, metric: .cost, money: yuan)
    }
    #expect(labels == ["¥0", "¥2,000", "¥4,000", "¥6,000", "¥8,000"])
    #expect(TrendsAxis.valueTicks(maximum: 2, integral: true) == [0, 1, 2])
    #expect(TrendsAxis.valueLabel(0, metric: .cost, money: .usd) == "$0")
    #expect(TrendsAxis.valueLabel(1_500, metric: .cost, money: .usd) == "$1,500")
    #expect(TrendsAxis.valueLabel(1_500, metric: .cost, money: .cny(rate: 7)) == "¥10,500")
}

@Test(arguments: [(24, TimeBucket.hour), (28, .sixHours), (30, .day), (400, .day), (10, .hour)])
func timeTicksFitWidth(count: Int, bucket: TimeBucket) {
    let starts = (0..<count).map { base.addingTimeInterval(Double($0) * bucket.seconds) }
    for width: CGFloat in [300, 600, 1_050] {
        let ticks = TrendsAxis.timeTicks(starts: starts, bucket: bucket, width: width, calendar: calendar)
        #expect(!ticks.isEmpty)
        #expect(ticks.count <= Int(width / TrendsAxis.minLabelSpacing))
    }
}

@Test func dayTicksAlwaysIncludeLastDay() {
    let starts = (0..<30).map { base.addingTimeInterval(Double($0) * day) }
    let ticks = TrendsAxis.timeTicks(starts: starts, bucket: .day, width: 600, calendar: calendar)
    #expect(ticks.last?.date == base.addingTimeInterval(29.5 * day))
    #expect(TrendsAxis.timeTicks(starts: [], bucket: .day, width: 600, calendar: calendar).isEmpty)
}

@Test func comparisonText() {
    #expect(TrendsText.comparison(current: 85, previous: 100, range: .last7Days) == "比前 7 天少 15%")
    #expect(TrendsText.comparison(current: 120, previous: 100, range: .last30Days) == "比前 30 天多 20%")
    #expect(TrendsText.comparison(current: 100, previous: 100, range: .last24Hours) == "与前 24 小时持平")
    #expect(TrendsText.comparison(current: 1, previous: nil, range: .all) == nil)
    #expect(TrendsText.comparison(current: 1, previous: 0, range: .all) == nil)
    #expect(TrendsText.hitRateComparison(current: 0.9, previous: 0.93, range: .last7Days) == "比前 7 天低 3 个百分点")
    #expect(TrendsText.hitRateComparison(current: nil, previous: 0.5, range: .last7Days) == nil)
}

@Test func periodAndTitles() {
    let late = base.addingTimeInterval(18 * hour)
    #expect(TrendsText.period(late, bucket: .sixHours, calendar: calendar) == "12月20日 周日 18:00–24:00")
    #expect(TrendsText.period(base, bucket: .day, calendar: calendar, showsWeekday: false) == "12月20日")
    #expect(TrendsText.chartTitle(.sixHours) == "每 6 小时用量")
}

@Test func busiestCellAndHeatText() {
    let cells = [(3, 14, 5.0), (2, 9, 5.0), (1, 1, 1.0)].map {
        HeatCell(weekday: $0.0, hour: $0.1, totals: UsageTotals(costUSD: $0.2))
    }
    #expect(TrendsText.busiest(cells, metric: .cost)?.weekday == 2)
    #expect(TrendsText.busiest(cells, metric: .requests) == nil)
    #expect(TrendsText.busiestSentence(cells[0]) == "最常用的时段是周三 14:00")
    let cost = TrendsText.heatCell(weekday: 3, hour: 14, value: 12.3, metric: .cost, money: .usd)
    #expect(cost == "周三 14:00–15:00 · $12.30")
    let requests = TrendsText.heatCell(weekday: 7, hour: 23, value: 2, metric: .requests, money: .usd)
    #expect(requests == "周日 23:00–24:00 · 2 次请求")
    #expect(TrendsText.heatOpacity(value: 0, maximum: 5) == 0)
    #expect(TrendsText.heatOpacity(value: 5, maximum: 5) == 1)
}

@Test func rankingSharesAndLimit() {
    let rows = (1...12).map { row("r\($0)", cost: Double($0)) }
    let ranked = Ranking.rows(rows, metric: .cost, total: 100)
    #expect(ranked.count == Ranking.maxRows)
    #expect(ranked.first?.id == "r12")
    #expect(ranked.first?.share == 0.12)
    #expect(ranked.first?.barFraction == 1)
    let unknownTotal = Ranking.rows([row("a", cost: 1), row("b", cost: 3)], metric: .cost, total: 0)
    #expect(unknownTotal.map(\.share) == [0.75, 0.25])
    #expect(Ranking.rows([row("a", cost: 0)], metric: .cost, total: 0).first?.share == 0)
}
