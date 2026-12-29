import Contracts
import DesignKit
import SwiftUI

/// 页面内部的初始选择，只供预览截图使用。
package struct TrendsInitialSelection {
    var showsTable: Bool
    var dimension: BreakdownDimension
    var hoveredSlot: Int?
    var hoveredHeat: Int?
    var hoveredRow: Int?

    /// 逐项创建。
    package init(
        showsTable: Bool = false, dimension: BreakdownDimension = .project, hoveredSlot: Int? = nil,
        hoveredHeat: Int? = nil, hoveredRow: Int? = nil
    ) {
        self.showsTable = showsTable
        self.dimension = dimension
        self.hoveredSlot = hoveredSlot
        self.hoveredHeat = hoveredHeat
        self.hoveredRow = hoveredRow
    }
}

/// 「用量走势」页：按模型与时间查看用量。
public struct TrendsPage: View {
    private static let sideBySideWidth: CGFloat = 940
    private static let loadingOpacity = 0.5

    private let state: TrendsState
    private let actions: TrendsActions
    private let catalog: any ModelCatalog
    private let initial: TrendsInitialSelection

    /// 创建页面。
    public init(state: TrendsState, actions: TrendsActions, catalog: any ModelCatalog) {
        self.init(state: state, actions: actions, catalog: catalog, initial: TrendsInitialSelection())
    }

    /// 带初始选择创建页面。
    package init(
        state: TrendsState, actions: TrendsActions, catalog: any ModelCatalog, initial: TrendsInitialSelection
    ) {
        self.state = state
        self.actions = actions
        self.catalog = catalog
        self.initial = initial
    }

    private var metric: Binding<UsageMetric> { Binding(get: { state.metric }, set: actions.setMetric) }

    /// 视图内容。
    public var body: some View {
        PageScaffold(title: "用量走势") {
            Button(action: actions.exportCSV) { Label("导出 CSV", systemImage: "square.and.arrow.up") }
                .help("导出当前筛选范围的明细")
        } content: {
            TrendsFilterBar(state: state, actions: actions, metric: metric)
            Group {
                SummaryCard(state: state)
                UsageChartCard(state: state, catalog: catalog, metric: state.metric, initial: initial)
                AdaptivePair(threshold: Self.sideBySideWidth, spacing: Metrics.gap) {
                    RankingCard(
                        state: state, actions: actions, catalog: catalog, metric: state.metric, initial: initial
                    )
                    .zIndex(1)
                    HeatmapCard(state: state, metric: state.metric, initialHover: initial.hoveredHeat)
                }
            }
            .opacity(state.isLoading ? Self.loadingOpacity : 1)
        }
    }
}
