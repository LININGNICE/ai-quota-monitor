import AppKit
import Contracts
import DesignKit
import Fixtures
import TrendsUI

// 用示例数据把页面渲染成图片：swift run TrendsUIPreview <输出目录>
NSApplication.shared.setActivationPolicy(.prohibited)
let directory = CommandLine.arguments.dropFirst().first ?? NSTemporaryDirectory()

struct Scene {
    var name: String
    var state: TrendsState
    var width: CGFloat = 1_000
    var height: CGFloat = 1_500
    var initial = TrendsInitialSelection()
}

func filtered(_ models: Set<String>) -> TrendsState {
    var state = Fixtures.trends()
    state.query.models = models
    state.points = state.points.filter { models.contains($0.model) }
    let ratio = Fixtures.totals(state.points).costUSD / state.totals.costUSD
    state.totals = Fixtures.totals(state.points)
    state.previousTotals = nil
    state.breakdowns = state.breakdowns.mapValues { rows in
        rows.map { row in
            var row = row
            row.totals.costUSD *= ratio
            row.totals.requests = Int(Double(row.totals.requests) * ratio)
            row.totals.tokens.cacheRead = Int(Double(row.totals.tokens.cacheRead) * ratio)
            row.totals.tokens.cacheWrite5m = Int(Double(row.totals.tokens.cacheWrite5m) * ratio)
            row.costByModel = row.costByModel.filter { models.contains($0.key) }
            return row
        }
    }
    return state
}

func only(_ vendor: AIVendor) -> TrendsState {
    let models = Set(Fixtures.trends().availableModels.map(\.id).filter { ModelID.vendor($0) == vendor })
    var state = filtered(models)
    state.query = TrendsQuery(vendor: vendor)
    return state
}

func measured(_ state: TrendsState, by metric: UsageMetric) -> TrendsState {
    var state = state
    state.metric = metric
    return state
}

func emptyState() -> TrendsState {
    var state = Fixtures.trends(.today)
    state.points = []
    state.totals = UsageTotals()
    state.previousTotals = nil
    state.breakdowns = [:]
    state.heat = []
    state.ingest = .indexing(IngestProgress(filesDone: 3, filesTotal: 10, bytesDone: 35, bytesTotal: 100))
    return state
}

func oddState() -> TrendsState {
    var state = Fixtures.trends(.last30Days)
    state.totals.unpricedRequests = 12
    state.isLoading = true
    state.points += state.points.filter { $0.model.contains("haiku") }.map {
        UsagePoint(start: $0.start, model: "claude-opus-5", tokens: $0.tokens, costUSD: 20, requests: 30)
    }
    state.availableModels.append(Fixtures.catalog.info(for: "claude-opus-5"))
    if var rows = state.breakdowns[.project], !rows.isEmpty {
        rows[0].title = "a-very-long-project-directory-name-for-truncation-check"
        rows[0].subtitle = "/Users/demo/work/deeply/nested/folders/a-very-long-project-directory-name"
        state.breakdowns[.project] = rows
    }
    return state
}

var scenes: [Scene] = UsageRange.allCases.flatMap { range in
    [760, 1_180].map { width in
        Scene(name: "\(range.rawValue)-\(width)", state: Fixtures.trends(range), width: CGFloat(width))
    }
}
scenes += [
    Scene(name: "default", state: Fixtures.trends()),
    Scene(name: "claude", state: only(.claude)), Scene(name: "gpt", state: only(.gpt)),
    Scene(name: "gemini", state: only(.gemini)),
    Scene(name: "empty", state: emptyState(), width: 760),
    Scene(name: "single", state: measured(filtered(["claude-opus-5-6"]), by: .tokens)),
    Scene(name: "table", state: Fixtures.trends(), width: 760, initial: .init(showsTable: true)),
    Scene(
        name: "hover", state: Fixtures.trends(), width: 1_180,
        initial: .init(hoveredSlot: 17, hoveredHeat: 314, hoveredRow: 1)),
    Scene(name: "odd", state: measured(oddState(), by: .requests), width: 760),
]

try MainActor.assumeIsolated {
    for scene in scenes {
        for dark in [false, true] {
            let page = TrendsPage(
                state: scene.state, actions: .init(), catalog: Fixtures.catalog, initial: scene.initial)
            try Snapshot.write(
                page, size: CGSize(width: scene.width, height: scene.height), dark: dark,
                to: "\(directory)/\(scene.name)-\(dark ? "dark" : "light").png")
        }
    }
}
