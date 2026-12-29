import Contracts
import DesignKit
import SwiftUI

/// 额度走势卡片：范围选择、图表或表格。
struct TrendCard: View {
    let state: OverviewState
    let window: QuotaWindow?
    @Binding var range: TrendRange
    @Binding var showsTable: Bool
    var initialHover: Date?

    static let plotHeight: CGFloat = 260

    var body: some View {
        Card {
            CardHeader(window.map { "额度走势 · \($0.fullTitle)" } ?? "额度走势", subtitle: past) { controls }
            content
        }
    }

    private var past: String? {
        window.flatMap { OverviewText.pastCycles($0, samples: state.history[$0.id] ?? [], now: state.now) }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Picker("时间范围", selection: $range) {
                ForEach(TrendRange.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            Toggle(isOn: $showsTable) { Label("表格", systemImage: "tablecells") }
                .toggleStyle(.button).fixedSize().help("用表格查看同样的数据")
        }
    }

    @ViewBuilder private var content: some View {
        if let window, let data = data(window), !data.samples.isEmpty {
            if showsTable {
                TrendTable(rows: TrendMath.tableRows(data.samples), now: state.now)
                    .frame(height: Self.plotHeight)
            } else {
                TrendChart(
                    data: data, level: OverviewText.level(window, state.forecasts[window.id]), now: state.now,
                    initialHover: initialHover
                )
                .frame(height: Self.plotHeight)
                TrendLegend(data: data, level: OverviewText.level(window, state.forecasts[window.id]))
            }
        } else {
            empty.frame(height: Self.plotHeight)
        }
    }

    private var empty: EmptyState {
        if range == .cycle, let window, window.resetsAt == nil {
            return EmptyState(
                symbol: "chart.xyaxis.line", title: "本周期还没开始",
                message: "开始使用后这里会显示走势；之前的记录可以切换到 24 小时或更长范围查看")
        }
        return EmptyState(
            symbol: "chart.xyaxis.line", title: "还没有走势数据",
            message: "应用运行后会每隔几分钟记录一次，走势会逐渐补全")
    }

    private func data(_ window: QuotaWindow) -> TrendData? {
        TrendMath.data(
            range: range, window: window, history: state.history[window.id] ?? [],
            forecast: state.forecasts[window.id], now: state.now)
    }
}

/// 走势数据表。
struct TrendTable: View {
    let rows: [QuotaSample]
    let now: Date

    var body: some View {
        VStack(spacing: 0) {
            row("时间", "已用", "来源").foregroundStyle(Palette.textSecondary)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { sample in
                        row(
                            Fmt.moment(sample.at, now: now), Fmt.percent(sample.usedPercent),
                            sample.source.title
                        )
                        .foregroundStyle(Palette.textPrimary)
                        Divider().opacity(0.5)
                    }
                }
            }
        }
        .font(.system(size: 12).monospacedDigit())
    }

    private func row(_ time: String, _ used: String, _ source: String) -> some View {
        HStack {
            Text(time).frame(maxWidth: .infinity, alignment: .leading)
            Text(used).frame(width: 80, alignment: .trailing)
            Text(source).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.vertical, 5).padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}

extension QuotaSample.Source {
    var title: String {
        switch self {
        case .official: "官方读数"
        case .estimated: "本机估算"
        }
    }
}
