import Charts
import Contracts
import DesignKit
import SwiftUI

/// 最近 24 小时的并行走势。
struct ConcurrencyCard: View {
    private static let barFill = 0.75
    private static let height: CGFloat = 180
    private static let tooltipWidth: CGFloat = 170

    let state: RunningState
    let catalog: any ModelCatalog
    @State private var hovered: Date?

    init(state: RunningState, catalog: any ModelCatalog, hovered: Date?) {
        self.state = state
        self.catalog = catalog
        _hovered = State(initialValue: hovered)
    }

    var body: some View {
        let series = ConcurrencySeries(
            points: state.concurrency, interval: state.interval, bucket: state.bucket, catalog: catalog)
        Card {
            CardHeader("并行走势", subtitle: "最近 24 小时，每 10 分钟有多少个会话或子 Agent 在工作") {
                if let peak = series.peak {
                    Text("最多同时 \(peak.count) 个 · \(Fmt.moment(peak.at, now: state.now))")
                        .font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
                }
            }
            if series.segments.isEmpty {
                EmptyState(symbol: "chart.bar", title: "最近 24 小时没有活动", message: "有会话工作后，这里会画出走势。")
            } else {
                chart(series)
                ModelLegend(series.models)
            }
        }
    }

    private func chart(_ series: ConcurrencySeries) -> some View {
        let top = max(4, series.peak?.count ?? 0)
        return Chart {
            ForEach(series.segments) { segment in
                RectangleMark(
                    xStart: .value("开始", max(segment.start, state.interval.start)),
                    xEnd: .value("结束", barEnd(segment.start)),
                    yStart: .value("下", segment.low), yEnd: .value("上", segment.high)
                )
                .foregroundStyle(Palette.color(for: segment.info))
                .opacity(hovered == nil || hovered == segment.start ? 1 : 0.45)
                .accessibilityLabel("\(Fmt.clock(segment.start)) \(segment.info.displayName)")
                .accessibilityValue("\(segment.high - segment.low) 个")
            }
        }
        .chartXScale(domain: state.interval.start...max(state.interval.end, state.interval.start + 1))
        .chartYScale(domain: 0...top)
        .chartXAxis {
            AxisMarks(values: ConcurrencySeries.axisDates(in: state.interval)) { value in
                AxisGridLine().foregroundStyle(Palette.grid)
                AxisValueLabel(anchor: .top) {
                    if let date = value.as(Date.self) {
                        Text(Fmt.clock(date)).foregroundStyle(Palette.textSecondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(Palette.grid)
                AxisValueLabel().foregroundStyle(Palette.textSecondary)
            }
        }
        .chartOverlay { proxy in overlay(proxy, series: series) }
        .frame(height: Self.height)
    }

    private func barEnd(_ start: Date) -> Date {
        min(start.addingTimeInterval(state.bucket.seconds * Self.barFill), state.interval.end)
    }

    private func overlay(_ proxy: ChartProxy, series: ConcurrencySeries) -> some View {
        GeometryReader { geometry in
            let plot = proxy.plotFrame.map { geometry[$0] } ?? .zero
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle())
                    .onContinuousHover { phase in
                        guard case .active(let point) = phase,
                            let date: Date = proxy.value(atX: point.x - plot.minX)
                        else {
                            hovered = nil
                            return
                        }
                        let start = state.bucket.start(of: date)
                        hovered = series.totals[start] != nil ? start : nil
                    }
                if let hovered, let x = proxy.position(forX: hovered) {
                    tooltip(hovered, series: series)
                        .frame(width: Self.tooltipWidth, alignment: .leading)
                        .offset(x: Self.tooltipX(plot.minX + x, width: geometry.size.width))
                        .allowsHitTesting(false)
                }
            }
        }
    }

    /// 提示框放在柱子右侧，放不下时放左侧。
    static func tooltipX(_ anchor: CGFloat, width: CGFloat) -> CGFloat {
        let right = anchor + 12
        return right + tooltipWidth <= width ? right : max(0, anchor - 12 - tooltipWidth)
    }

    private func tooltip(_ start: Date, series: ConcurrencySeries) -> some View {
        TooltipBox {
            Text(Fmt.moment(start, now: state.now)).foregroundStyle(Palette.textSecondary)
            Text("共 \(series.totals[start] ?? 0) 个").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.textPrimary)
            ForEach(series.segments(at: start)) { segment in
                HStack {
                    ModelLabel(segment.info, size: 11.5)
                    Spacer(minLength: 8)
                    Text("\(segment.high - segment.low)").foregroundStyle(Palette.textPrimary)
                }
            }
        }
    }
}
