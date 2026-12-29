import Contracts
import DesignKit
import Foundation

/// 「模型」页顶部的三个数字。
struct ModelsSummary: Equatable {
    var available: Int
    var used: Int
    var running: Int
    var tasks: Int

    init(state: ModelsState) {
        available = state.catalog.count
        used = state.usage.filter { $0.totals.requests > 0 }.count
        running = state.busyByModel.values.filter { $0 > 0 }.count
        tasks = state.busyByModel.values.reduce(state.unidentifiedBusy, +)
    }
}

/// 用量表格的列。
enum UsageColumn: CaseIterable, Hashable {
    case model, running, cost, tokens, requests, hitRate, perRequest, price, lastUsed

    var title: String {
        switch self {
        case .model: "模型"
        case .running: "运行中"
        case .cost: "等价费用"
        case .tokens: "Token"
        case .requests: "请求数"
        case .hitRate: "缓存命中"
        case .perRequest: "每次平均费用"
        case .price: "单价 输入 / 输出"
        case .lastUsed: "最近使用"
        }
    }

    /// 列宽；模型列是最小宽度，会占用剩余空间。
    var width: CGFloat {
        switch self {
        case .model: 104
        case .running: 48
        case .cost: 112
        case .tokens: 70
        case .requests: 52
        case .hitRate: 58
        case .perRequest: 80
        case .price: 96
        case .lastUsed: 72
        }
    }

    static let spacing: CGFloat = 10

    static func totalWidth(_ columns: [UsageColumn]) -> CGFloat {
        columns.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, columns.count - 1))
    }

    /// 放不下时依次隐藏「每次平均费用」和「缓存命中率」。
    static func visible(in width: CGFloat) -> [UsageColumn] {
        var columns = allCases
        for column in [UsageColumn.perRequest, .hitRate] where totalWidth(columns) > width {
            columns.removeAll { $0 == column }
        }
        return columns
    }
}

/// 表格排序方式。
struct UsageSort: Equatable {
    var column: UsageColumn = .cost
    var ascending = false

    /// 点击列名：同一列反向；换列时模型名从头排，数值从大到小。
    func toggled(_ clicked: UsageColumn) -> UsageSort {
        if clicked == column { return UsageSort(column: column, ascending: !ascending) }
        return UsageSort(column: clicked, ascending: clicked == .model)
    }
}

/// 表格中的一行。
struct UsageRow: Identifiable, Equatable {
    var info: ModelInfo
    var usage: ModelUsage?
    var running: Int
    var share: Double

    var id: String { info.id }
    var requests: Int { usage?.totals.requests ?? 0 }
    var isUsed: Bool { requests > 0 || running > 0 }

    /// 费用；价格未知且没有算出费用时为 nil。
    var cost: Double? {
        let value = usage?.totals.costUSD ?? 0
        return info.price == nil && value == 0 && requests > 0 ? nil : value
    }

    var tokens: Int { usage?.totals.tokens.total ?? 0 }
    var hitRate: Double? { usage?.totals.tokens.cacheHitRate }

    var costPerRequest: Double? {
        guard requests > 0, let cost else { return nil }
        return cost / Double(requests)
    }

    fileprivate func sortValue(_ column: UsageColumn) -> Double? {
        switch column {
        case .model: Double(info.family.order * 1_000 + info.generation)
        case .running: Double(running)
        case .cost: cost
        case .tokens: Double(tokens)
        case .requests: Double(requests)
        case .hitRate: hitRate
        case .perRequest: costPerRequest
        case .price: info.price?.base.input
        case .lastUsed: usage?.lastUsed.timeIntervalSince1970
        }
    }

    /// 合并目录、用量和运行数量，按指定方式排序；没有数值的行总在最后。
    static func build(
        state: ModelsState, catalog: any ModelCatalog, showUnused: Bool, sort: UsageSort
    ) -> [UsageRow] {
        let usage = Dictionary(state.usage.map { ($0.model, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = Set(state.catalog.map(\.id)).union(usage.keys).union(state.busyByModel.keys)
        let total = state.usage.map(\.totals.costUSD).reduce(0, +)
        let rows = ids.map { id in
            UsageRow(
                info: catalog.info(for: id), usage: usage[id], running: state.busyByModel[id] ?? 0,
                share: total > 0 ? (usage[id]?.totals.costUSD ?? 0) / total : 0)
        }
        return rows.filter { showUnused || $0.isUsed }.sorted { left, right in
            switch (left.sortValue(sort.column), right.sortValue(sort.column)) {
            case (let a?, let b?) where a != b: return sort.ascending ? a < b : a > b
            case (.some, nil): return true
            case (nil, .some): return false
            default: return ModelOrder.precedes(left.info, right.info)
            }
        }
    }
}

/// 模型的固定顺序：系列顺序，同系列由新到旧。
enum ModelOrder {
    static func precedes(_ a: ModelInfo, _ b: ModelInfo) -> Bool {
        if a.family != b.family { return a.family.order < b.family.order }
        if a.generation != b.generation { return a.generation < b.generation }
        return a.id > b.id
    }
}

/// 单价的写法。
enum PriceText {
    private static let thousand = 1_000

    static func short(_ price: ModelPrice?, money: MoneyStyle) -> String {
        guard let base = price?.base else { return "未知" }
        if base.input == 0, base.output == 0 { return "免费" }
        return "\(money.price(base.input)) / \(money.price(base.output))"
    }

    static func long(_ price: ModelPrice?, money: MoneyStyle) -> String {
        guard let base = price?.base else { return "价格未知" }
        return "输入 \(money.price(base.input)) · 输出 \(money.price(base.output)) / 百万 token"
    }

    /// 标准价格以外的几档，例如 `优先处理 $16 / $80 · 超过 272K $16 / $60`；没有时是一条横线。
    static func others(_ price: ModelPrice, vendor: AIVendor, money: MoneyStyle) -> String {
        let pair = { (rates: PriceRates) in "\(money.price(rates.input)) / \(money.price(rates.output))" }
        let fast = price.fast.map { "\(fastTitle(vendor)) \(pair($0))" }
        let long = price.longPrompt.map { rates in
            "超过 \((price.longPromptThreshold ?? 0) / thousand)K \(pair(rates))"
        }
        let parts = [fast, long].compactMap { $0 }
        return parts.isEmpty ? "–" : parts.joined(separator: " · ")
    }

    private static func fastTitle(_ vendor: AIVendor) -> String {
        switch vendor {
        case .gpt: "优先处理"
        case .deepseek: "高峰时段"
        case .claude, .gemini, .local: "快速模式"
        }
    }
}

/// 默认模型卡片的排布规则。
enum DefaultModelLayout {
    static let primaryCount = 6
    static let minCardWidth: CGFloat = 210
    static let spacing: CGFloat = 10

    static func columns(for width: CGFloat) -> Int {
        min(4, max(2, Int((width + spacing) / (minCardWidth + spacing))))
    }

    static func split(_ options: [DefaultModelOption]) -> (primary: [DefaultModelOption], more: [DefaultModelOption]) {
        (Array(options.prefix(primaryCount)), Array(options.dropFirst(primaryCount)))
    }

    /// 当前值不在任何选项里时返回它。
    static func customValue(current: DefaultModelState?, options: [DefaultModelOption]) -> String? {
        guard let value = current?.value, !options.contains(where: { $0.value == value }) else { return nil }
        return value
    }

    static func isCurrent(_ option: DefaultModelOption, current: DefaultModelState?) -> Bool {
        guard let current else { return false }
        return current.value == option.value
    }
}
