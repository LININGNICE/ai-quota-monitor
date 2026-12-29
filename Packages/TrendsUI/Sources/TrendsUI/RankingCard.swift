import Contracts
import DesignKit
import SwiftUI

/// 项目、会话或 Agent 类型的排行。
struct RankingCard: View {
    let state: TrendsState
    let actions: TrendsActions
    let catalog: any ModelCatalog
    let metric: UsageMetric
    @State private var dimension: BreakdownDimension
    @State private var hovered: String?
    private let initialRow: Int?

    init(
        state: TrendsState, actions: TrendsActions, catalog: any ModelCatalog, metric: UsageMetric,
        initial: TrendsInitialSelection
    ) {
        self.state = state
        self.actions = actions
        self.catalog = catalog
        self.metric = metric
        initialRow = initial.hoveredRow
        _dimension = State(initialValue: initial.dimension)
    }

    var body: some View {
        let rows = Ranking.rows(
            state.breakdowns[dimension] ?? [], metric: metric,
            total: TrendsText.amount(state.totals, metric: metric))
        let initialID = initialRow.flatMap { rows.indices.contains($0) ? rows[$0].id : nil }
        let active = hovered ?? initialID
        Card {
            CardHeader("排行", subtitle: "按\(metric.title)") {
                Picker("排行维度", selection: $dimension) {
                    ForEach(BreakdownDimension.allCases) { Text($0.title).tag($0) }
                }
                .segmentedStyle()
            }
            if rows.isEmpty, state.isWaitingForData {
                LoadingPlaceholder()
            } else if rows.isEmpty {
                EmptyState(symbol: "list.number", title: "没有可排行的用量", message: "这段时间还没有记录。")
            } else {
                VStack(spacing: 2) {
                    ForEach(rows) { item in
                        rowView(item, isActive: active == item.id)
                            .zIndex(active == item.id ? 1 : 0)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private func rowView(_ item: RankedRow, isActive: Bool) -> some View {
        RankingRowView(item: item, metric: metric, isActive: isActive, models: models(item.row)) { inside in
            if inside {
                hovered = item.id
            } else if hovered == item.id {
                hovered = nil
            }
        }
        .contextMenu {
            if dimension == .project {
                Button("在访达中显示") { actions.revealProject(item.id) }
            }
        }
        .accessibilityActions {
            if dimension == .project {
                Button("在访达中显示") { actions.revealProject(item.id) }
            }
        }
    }

    private func models(_ row: BreakdownRow) -> [(model: ModelInfo, cost: Double)] {
        row.costByModel.filter { $0.value > 0 }
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map { (model: catalog.info(for: $0.key), cost: $0.value) }
    }
}

/// 排行里的一行：名称、条形、数值和占比。
private struct RankingRowView: View {
    private static let height: CGFloat = 36
    private static let nameWidth: CGFloat = 150
    private static let valueWidth: CGFloat = 70
    private static let shareWidth: CGFloat = 40
    private static let barHeight: CGFloat = 10
    private static let barRadius: CGFloat = 4

    let item: RankedRow
    let metric: UsageMetric
    let isActive: Bool
    let models: [(model: ModelInfo, cost: Double)]
    let setHovered: (Bool) -> Void
    @Environment(\.money) private var money
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.row.title).font(.system(size: 12)).foregroundStyle(Palette.textPrimary)
                if let subtitle = item.row.subtitle, subtitle != item.row.title {
                    Text(subtitle).font(.system(size: 10.5)).foregroundStyle(Palette.textSecondary)
                }
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(width: Self.nameWidth, alignment: .leading)
            .help([item.row.title, item.row.subtitle].compactMap { $0 }.joined(separator: "\n"))
            bar
            Text(TrendsText.value(item.value, metric: metric, money: money))
                .font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(Palette.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: Self.valueWidth, alignment: .trailing)
            Text(Fmt.share(item.share))
                .font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Palette.textSecondary)
                .frame(width: Self.shareWidth, alignment: .trailing)
        }
        .padding(.horizontal, 6)
        .frame(height: Self.height)
        .background(isActive ? Palette.fill : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .focusable()
        .focused($isFocused)
        .onChange(of: isFocused) { _, focused in setHovered(focused) }
        .onHover(perform: setHovered)
        .accessibilityElement(children: .combine)
        .overlay(alignment: .topTrailing) { if isActive && !models.isEmpty { tooltip } }
    }

    private var bar: some View {
        GeometryReader { proxy in
            UnevenRoundedRectangle(bottomTrailingRadius: Self.barRadius, topTrailingRadius: Self.barRadius)
                .fill(Palette.sequential)
                .frame(width: max(2, proxy.size.width * item.barFraction))
        }
        .frame(height: Self.barHeight)
    }

    private var tooltip: some View {
        TooltipBox {
            Text("各模型等价费用").foregroundStyle(Palette.textSecondary)
            ForEach(models, id: \.model.id) { entry in
                ModelValueLine(model: entry.model, value: money.text(entry.cost))
            }
        }
        .fixedSize()
        .offset(x: -(Self.valueWidth + Self.shareWidth), y: Self.height)
        .allowsHitTesting(false)
    }
}
