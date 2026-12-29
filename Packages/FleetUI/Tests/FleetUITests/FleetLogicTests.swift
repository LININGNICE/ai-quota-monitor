import Contracts
import Fixtures
import Foundation
import Testing

@testable import FleetUI

private let catalog = Fixtures.catalog

private func rows(showUnused: Bool = false, sort: UsageSort = UsageSort()) -> [UsageRow] {
    UsageRow.build(state: Fixtures.models, catalog: catalog, showUnused: showUnused, sort: sort)
}

private func agent(
    _ id: String, session: String? = nil, status: AgentStatus = .busy, model: String? = "claude-opus-5-6"
) -> RunningAgent {
    RunningAgent(
        id: id, sessionID: session ?? id, agentType: session == nil ? nil : "worker", title: id, project: "/p",
        model: model, status: status)
}

@Test func summaryCountsModels() {
    let summary = ModelsSummary(state: Fixtures.models)
    #expect(summary.available == Fixtures.catalog.models.count)
    #expect(summary.used == 11)
    #expect(summary.running == Fixtures.running.busyByModel.count)
    #expect(summary.tasks == Fixtures.running.busy.count)
}

@Test func rowsDefaultToCostDescendingAndHideUnused() {
    let costs = rows().compactMap(\.cost)
    #expect(costs == costs.sorted(by: >))
    #expect(rows().count == 11)
    #expect(rows(showUnused: true).count == Fixtures.catalog.models.count)
    #expect(abs(rows().map(\.share).reduce(0, +) - 1) < 0.0001)
}

@Test func sortTogglesAndKeepsMissingValuesLast() {
    #expect(UsageSort().toggled(.cost).ascending)
    #expect(!UsageSort().toggled(.tokens).ascending)
    #expect(UsageSort().toggled(.model).ascending)
    for ascending in [true, false] {
        let sorted = rows(showUnused: true, sort: UsageSort(column: .perRequest, ascending: ascending))
        #expect(sorted.suffix(2).allSatisfy { $0.costPerRequest == nil })
    }
}

@Test func unknownPriceHasNoCost() {
    var state = ModelsState()
    state.usage = [
        ModelUsage(model: "mystery", totals: UsageTotals(requests: 3, unpricedRequests: 3), lastUsed: Fixtures.now)
    ]
    let row = UsageRow.build(state: state, catalog: catalog, showUnused: false, sort: UsageSort()).first
    #expect(row?.cost == nil)
    #expect(row?.costPerRequest == nil)
    #expect(PriceText.short(row?.info.price, money: .usd) == "未知")
}

@Test func narrowTableHidesColumnsInOrder() {
    #expect(UsageColumn.visible(in: 1_100) == UsageColumn.allCases)
    let narrow = UsageColumn.visible(in: 674)
    #expect(!narrow.contains(.perRequest))
    #expect(UsageColumn.totalWidth(narrow) <= 674)
    let narrowest = UsageColumn.visible(in: 0)
    #expect(!narrowest.contains(.hitRate) && !narrowest.contains(.perRequest))
}

@Test func priceAndDefaultModelLayout() {
    let free = PriceRates(input: 0, output: 0, cacheWrite5m: 0, cacheWrite1h: 0, cacheRead: 0)
    #expect(PriceText.short(ModelPrice(base: free), money: .usd) == "免费")
    #expect(DefaultModelLayout.columns(for: 300) == 2)
    #expect(DefaultModelLayout.columns(for: 674) == 3)
    #expect(DefaultModelLayout.columns(for: 2_000) == 4)
    let options = Fixtures.models.options
    #expect(DefaultModelLayout.split(options + options).primary.count == 6)
    #expect(DefaultModelLayout.split(options).more.isEmpty)
    let custom = DefaultModelState(value: "x", resolvedModelID: nil)
    #expect(DefaultModelLayout.customValue(current: custom, options: options) == "x")
    #expect(DefaultModelLayout.customValue(current: Fixtures.models.defaultModel, options: options) == nil)
    #expect(!DefaultModelLayout.isCurrent(options[0], current: nil))
    #expect(DefaultModelLayout.isCurrent(options[0], current: DefaultModelState(value: nil, resolvedModelID: nil)))
}

@Test func priceTableGroupsVendorsAndNamesTheTiers() {
    let groups = PriceGroup.build(catalog.models, includesOlder: false)
    #expect(groups.map(\.vendor) == [.claude, .gpt, .gemini, .deepseek])
    #expect(groups.flatMap(\.models).allSatisfy { $0.generation == 0 })
    let all = PriceGroup.build(catalog.models, includesOlder: true).flatMap(\.models)
    #expect(all.count == catalog.models.count)
    let base = PriceRates(input: 8, output: 40, cacheWrite5m: 10, cacheWrite1h: 20, cacheRead: 0.4)
    let fast = PriceRates(input: 16, output: 80, cacheWrite5m: 20, cacheWrite1h: 40, cacheRead: 0.8)
    let long = PriceRates(input: 16, output: 60, cacheWrite5m: 20, cacheWrite1h: 40, cacheRead: 0.8)
    let price = ModelPrice(base: base, fast: fast, longPrompt: long, longPromptThreshold: 272_000)
    #expect(PriceText.others(price, vendor: .gpt, money: .usd) == "优先处理 $16 / $80 · 超过 272K $16 / $60")
    #expect(PriceText.others(ModelPrice(base: base), vendor: .gemini, money: .usd) == "–")
    #expect(PriceText.short(price, money: .cny(rate: 7)) == "¥56 / ¥280")
}

@Test func runningSummaryAndActivity() {
    let summary = RunningSummary(snapshot: Fixtures.running)
    #expect(summary.busySessions == 2)
    #expect(summary.busySubagents == 3)
    #expect(summary.waiting == 1)
    #expect(summary.stalled == 1)
    let many = RunningSnapshot(
        takenAt: Fixtures.now,
        agents: (0..<23).map { agent("a\($0)") } + [agent("b", model: "claude-haiku-5-5"), agent("c", model: nil)])
    let activity = ModelActivity.build(snapshot: many, catalog: catalog)
    #expect(activity.map(\.tasks.count) == [23, 1])
    #expect(activity.first?.dots.count == 20)
    #expect(activity.first?.overflow == 3)
}

@Test func sessionsGroupOrderAndFold() {
    let agents =
        [agent("idle", status: .idle), agent("work")]
        + (0..<8).map { agent("sub\($0)", session: "work") } + [agent("wait", status: .waiting)]
    let groups = SessionGroup.build(agents)
    #expect(groups.map(\.id) == ["wait", "work", "idle"])
    #expect(groups.map(\.isIdle) == [false, false, true])
    #expect(groups[1].shownSubagents(expanded: false).count == 6)
    #expect(groups[1].shownSubagents(expanded: true).count == 8)
    #expect(groups[1].hiddenCount == 2)
}

@Test func concurrencyStacksAndFindsPeak() {
    let start = TimeBucket.tenMinutes.start(of: Fixtures.now.addingTimeInterval(-3_600))
    let later = start.addingTimeInterval(600)
    let points = [
        ConcurrencyPoint(start: start, model: "claude-sonnet-5-6", agents: 2),
        ConcurrencyPoint(start: start, model: "claude-opus-5-6", agents: 3),
        ConcurrencyPoint(start: later, model: "claude-opus-5-6", agents: 5),
        ConcurrencyPoint(start: Fixtures.now.addingTimeInterval(-90_000), model: "claude-opus-5-6", agents: 99),
    ]
    let series = ConcurrencySeries(
        points: points, interval: DateInterval(start: Fixtures.now.addingTimeInterval(-86_400), end: Fixtures.now),
        bucket: .tenMinutes, catalog: catalog)
    #expect(series.models.map(\.family) == [.opus, .sonnet])
    #expect(series.segments(at: start).map(\.low) == [0, 3])
    #expect(series.segments(at: start).map(\.high) == [3, 5])
    #expect(series.peak?.count == 5)
    #expect(series.peak?.at == start)
}

@Test func axisLabelsStayInsideTheChart() {
    let interval = DateInterval(start: Fixtures.now.addingTimeInterval(-86_400), end: Fixtures.now)
    let dates = ConcurrencySeries.axisDates(in: interval)
    #expect(dates.count >= 5)
    #expect(dates.allSatisfy { $0 >= interval.start && $0 < interval.end.addingTimeInterval(-3_600) })
}
