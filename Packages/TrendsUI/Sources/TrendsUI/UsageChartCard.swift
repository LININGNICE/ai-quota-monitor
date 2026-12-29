import Contracts
import DesignKit
import SwiftUI

/// 主图卡片：堆叠柱状图或表格。
struct UsageChartCard: View {
    private static let height: CGFloat = 280

    let state: TrendsState
    let catalog: any ModelCatalog
    let metric: UsageMetric
    let initial: TrendsInitialSelection
    @State private var showsTable: Bool

    init(state: TrendsState, catalog: any ModelCatalog, metric: UsageMetric, initial: TrendsInitialSelection) {
        self.state = state
        self.catalog = catalog
        self.metric = metric
        self.initial = initial
        _showsTable = State(initialValue: initial.showsTable)
    }

    var body: some View {
        let models = Set(state.points.map(\.model)).map { catalog.info(for: $0) }
        let series = state.showsVendors ? TrendsSeries.make(vendorsOf: models) : TrendsSeries.make(models: models)
        let slots = makeSlots(series)
        Card {
            CardHeader(TrendsText.chartTitle(state.bucket)) {
                Picker("显示方式", selection: $showsTable) {
                    Text("图表").tag(false)
                    Text("表格").tag(true)
                }
                .segmentedStyle()
            }
            IngestBanner(phase: state.ingest)
            if slots.allSatisfy({ $0.total == 0 }) {
                emptyView.frame(height: Self.height)
            } else {
                ModelLegend(series.map(\.info))
                content(series: series, slots: slots).frame(height: Self.height)
            }
        }
    }

    @ViewBuilder
    private func content(series: [TrendsSeries], slots: [TrendsSlot]) -> some View {
        if showsTable {
            UsageTable(series: series, slots: slots, bucket: state.bucket, metric: metric)
        } else {
            UsageBarChart(
                series: series, slots: slots, bucket: state.bucket, metric: metric, initialHover: initial.hoveredSlot)
        }
    }

    @ViewBuilder private var emptyView: some View {
        if state.isWaitingForData {
            LoadingPlaceholder()
        } else {
            EmptyState(
                symbol: "chart.bar", title: "这段时间没有用量",
                message: "换一个时间范围或模型试试；用过 Claude Code、Codex 或 Antigravity 之后，用量会出现在这里。")
        }
    }

    private func makeSlots(_ series: [TrendsSeries]) -> [TrendsSlot] {
        let calendar = Calendar.current
        let starts = ChartData.slotStarts(interval: state.interval, bucket: state.bucket, calendar: calendar)
        return ChartData.slots(
            points: state.points, series: series, starts: starts, bucket: state.bucket, metric: metric,
            calendar: calendar)
    }
}

/// 数据还没读出来时的占位。
struct LoadingPlaceholder: View {
    var body: some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("正在读取…").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension TrendsState {
    /// 这段时间用过的几家，按固定顺序；选中的一家没有用量时也在内。
    var vendors: [AIVendor] {
        Set(availableModels.map { ModelID.vendor($0.id) } + [query.vendor].compactMap { $0 })
            .sorted { $0.order < $1.order }
    }
    /// 是否显示按家筛选；选定了一家时总是显示，才能改回「全部」。
    var offersVendors: Bool { query.vendor != nil || vendors.count > 1 }
    /// 是否按家汇总：用过不止一家，又没有选定某一家或某些模型。
    var showsVendors: Bool { query.vendor == nil && query.models == nil && vendors.count > 1 }

    /// 数据还在路上；这时没有数据不代表没有用量。
    var isWaitingForData: Bool {
        switch ingest {
        case .idle, .indexing: true
        case .ready, .failed: isLoading
        }
    }
}

/// 读取本机记录时的提示。
private struct IngestBanner: View {
    let phase: IngestPhase

    var body: some View {
        switch phase {
        case .indexing(let progress):
            HStack(spacing: 8) {
                ProgressView(value: progress.fraction).frame(width: 120)
                Text("正在读取本机记录 \(Fmt.percent(progress.fraction * 100))")
            }
            .font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
        case .failed(let error):
            Label(error.message, systemImage: "exclamationmark.triangle")
                .font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
        case .idle, .ready:
            EmptyView()
        }
    }
}
