import Contracts
import DesignKit
import SwiftUI

/// 各模型用量表格。
struct UsageTableCard: View {
    let state: ModelsState
    let catalog: any ModelCatalog
    @State private var showUnused: Bool
    @State private var sort = UsageSort()
    @State private var width: CGFloat = 0

    init(state: ModelsState, catalog: any ModelCatalog, showUnused: Bool) {
        self.state = state
        self.catalog = catalog
        _showUnused = State(initialValue: showUnused)
    }

    var body: some View {
        let columns = UsageColumn.visible(in: width)
        let rows = UsageRow.build(state: state, catalog: catalog, showUnused: showUnused, sort: sort)
        Card {
            CardHeader("各模型用量", subtitle: state.range.title) {
                Toggle("显示没用过的模型", isOn: $showUnused).toggleStyle(.switch).controlSize(.mini)
                    .font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
            }
            VStack(spacing: 0) {
                header(columns)
                Hairline()
                if rows.isEmpty {
                    EmptyState(symbol: "tray", title: "这段时间没有用量", message: "换一个更长的时间范围看看。")
                }
                ForEach(rows) { row in
                    UsageRowView(row: row, columns: columns, now: state.now)
                    if row.id != rows.last?.id { Hairline() }
                }
            }
            .readWidth(into: $width)
            Text("等价费用按官方 API 价格折算，只用来比较用量；订阅用户不会按这个金额扣费")
                .font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
        }
    }

    private func header(_ columns: [UsageColumn]) -> some View {
        HStack(spacing: UsageColumn.spacing) {
            ForEach(columns, id: \.self) { column in
                Button {
                    sort = sort.toggled(column)
                } label: {
                    HStack(spacing: 2) {
                        Text(column.title).lineLimit(1).minimumScaleFactor(0.85)
                        if sort.column == column {
                            Image(systemName: sort.ascending ? "arrow.up" : "arrow.down")
                                .font(.system(size: 8, weight: .bold))
                        }
                    }
                    .font(.system(size: 11, weight: sort.column == column ? .semibold : .regular))
                    .foregroundStyle(sort.column == column ? Palette.textPrimary : Palette.textSecondary)
                    .usageCell(column)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("按「\(column.title)」排序")
                .accessibilityValue(sort.column == column ? (sort.ascending ? "从小到大" : "从大到小") : "")
            }
        }
        .padding(.bottom, 7)
    }
}

extension View {
    /// 按列设置宽度与对齐：模型列左对齐并占用剩余空间，其余右对齐。
    fileprivate func usageCell(_ column: UsageColumn) -> some View {
        frame(
            minWidth: column.width, maxWidth: column == .model ? .infinity : column.width,
            alignment: column == .model ? .leading : .trailing)
    }
}

private struct UsageRowView: View {
    let row: UsageRow
    let columns: [UsageColumn]
    let now: Date
    @Environment(\.money) private var money

    var body: some View {
        HStack(spacing: UsageColumn.spacing) {
            ForEach(columns, id: \.self) { column in
                cell(column).usageCell(column)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func cell(_ column: UsageColumn) -> some View {
        switch column {
        case .model: ModelLabel(row.info).help(row.info.id)
        case .running: number(row.running > 0 ? Fmt.count(row.running) : "–")
        case .cost: costCell
        case .tokens: number(row.requests > 0 ? Fmt.compact(Double(row.tokens)) : "–")
        case .requests: number(row.requests > 0 ? Fmt.count(row.requests) : "–")
        case .hitRate: number(row.hitRate.map(Fmt.share) ?? "–")
        case .perRequest: number(row.costPerRequest.map(money.text) ?? "–")
        case .price: number(PriceText.short(row.info.price, money: money))
        case .lastUsed: number(row.usage.map { Fmt.ago($0.lastUsed, now: now) } ?? "–")
        }
    }

    private var costCell: some View {
        VStack(alignment: .trailing, spacing: 3) {
            number(row.cost.map { row.requests > 0 ? money.text($0) : "–" } ?? "未知")
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.fill)
                    Capsule().fill(Palette.color(for: row.info))
                        .frame(width: row.share > 0 ? max(3, proxy.size.width * row.share) : 0)
                }
            }
            .frame(width: 72, height: 3)
            .help("占总费用的 \(Fmt.share(row.share))")
        }
    }

    private func number(_ text: String) -> some View {
        Text(text).font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.textPrimary)
            .lineLimit(1).minimumScaleFactor(0.8)
    }
}
