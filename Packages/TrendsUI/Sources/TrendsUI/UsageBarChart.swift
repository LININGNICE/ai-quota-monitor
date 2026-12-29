import Charts
import Contracts
import DesignKit
import SwiftUI

/// 按模型堆叠的柱状图，带悬停提示。
struct UsageBarChart: View {
    private static let edgePadding: CGFloat = 28
    private static let barFill: CGFloat = 0.7
    private static let segmentGap: CGFloat = 2
    private static let topRadius: CGFloat = 4
    private static let dimmed = 0.4
    /// 纵轴文字与横轴文字大致占用的宽高。
    private static let axisWidth: CGFloat = 52
    private static let axisHeight: CGFloat = 20
    private static let tooltipWidth: CGFloat = 200

    let series: [TrendsSeries]
    let slots: [TrendsSlot]
    let bucket: TimeBucket
    let metric: UsageMetric
    @Environment(\.money) private var money
    @State private var hovered: Int?

    init(series: [TrendsSeries], slots: [TrendsSlot], bucket: TimeBucket, metric: UsageMetric, initialHover: Int?) {
        self.series = series
        self.slots = slots
        self.bucket = bucket
        self.metric = metric
        _hovered = State(initialValue: initialHover)
    }

    var body: some View {
        GeometryReader { proxy in
            chart(size: proxy.size)
        }
    }

    private func chart(size: CGSize) -> some View {
        let plotWidth = max(1, size.width - Self.axisWidth - Self.edgePadding * 2)
        let xTicks = TrendsAxis.timeTicks(
            starts: slots.map(\.start), bucket: bucket, width: plotWidth, calendar: .current)
        let range = domain(ticks: xTicks)
        let slotCount = range.upperBound.timeIntervalSince(range.lowerBound) / bucket.seconds
        let slotWidth = plotWidth / CGFloat(max(1, slotCount))
        let barWidth = max(1, min(Metrics.maxBarWidth, slotWidth * Self.barFill))
        let maximum = slots.map(\.total).max() ?? 0
        let yTicks =
            metric == .cost
            ? TrendsAxis.costTicks(maximum: maximum, money: money)
            : TrendsAxis.valueTicks(maximum: maximum, integral: true)
        let top = yTicks.last ?? 1
        let gap = top * Double(Self.segmentGap / max(1, size.height - Self.axisHeight))
        return Chart {
            ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                bars(slot: slot, width: barWidth, gap: gap)
                    .opacity(hovered == nil || hovered == index ? 1 : Self.dimmed)
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: range, range: .plotDimension(padding: Self.edgePadding))
        .chartYScale(domain: 0...top)
        .chartXAxis { xAxis(xTicks) }
        .chartYAxis { yAxis(yTicks) }
        .chartOverlay { chartProxy in
            GeometryReader { geometry in
                hoverLayer(chartProxy, frame: chartProxy.plotFrame.map { geometry[$0] } ?? .zero)
            }
        }
        .accessibilityLabel(TrendsText.chartTitle(bucket))
    }

    @ChartContentBuilder
    private func bars(slot: TrendsSlot, width: CGFloat, gap: Double) -> some ChartContent {
        let middle = center(of: slot)
        ForEach(ChartData.segments(slot.values), id: \.seriesIndex) { segment in
            let bottom = segment.bottom == 0 ? 0 : min(segment.bottom + gap, segment.top)
            BarMark(
                x: .value("时间", middle), yStart: .value("起", bottom), yEnd: .value("止", segment.top),
                width: .fixed(width)
            )
            .foregroundStyle(Palette.color(for: series[segment.seriesIndex].info))
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: segment.isTop ? min(Self.topRadius, width / 2) : 0,
                    topTrailingRadius: segment.isTop ? min(Self.topRadius, width / 2) : 0))
        }
    }

    /// 横轴范围：覆盖所有柱中心和刻度，两端的标签才放得下。
    private func domain(ticks: [AxisTick]) -> ClosedRange<Date> {
        let fallback = Date(timeIntervalSince1970: 0)
        let first = [slots.first.map(center(of:)), ticks.first?.date].compactMap { $0 }.min() ?? fallback
        let last = [slots.last.map(center(of:)), ticks.last?.date].compactMap { $0 }.max() ?? first
        return first...max(last, first.addingTimeInterval(bucket.seconds))
    }

    private func center(of slot: TrendsSlot) -> Date { slot.start.addingTimeInterval(bucket.seconds / 2) }

    private func xAxis(_ ticks: [AxisTick]) -> some AxisContent {
        AxisMarks(values: ticks.map(\.date)) { value in
            AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
                if let date = value.as(Date.self), let tick = ticks.first(where: { $0.date == date }) {
                    Text(tick.label).font(.system(size: 10.5)).foregroundStyle(Palette.textSecondary).fixedSize()
                }
            }
        }
    }

    private func yAxis(_ ticks: [Double]) -> some AxisContent {
        AxisMarks(position: .leading, values: ticks) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                .foregroundStyle(value.as(Double.self) == 0 ? Palette.axis : Palette.grid)
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text(TrendsAxis.valueLabel(number, metric: metric, money: money)).font(.system(size: 10.5))
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: Self.axisWidth - 8, alignment: .trailing)
                }
            }
        }
    }

    private func hoverLayer(_ proxy: ChartProxy, frame: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        hovered = slotIndex(at: location.x - frame.minX, proxy: proxy)
                    case .ended:
                        hovered = nil
                    }
                }
            if let index = hovered, slots.indices.contains(index), slots[index].total > 0,
                let position = proxy.position(forX: center(of: slots[index]))
            {
                let x = frame.minX + position
                let flips = x > frame.midX
                tooltip(slots[index])
                    .offset(x: flips ? x - Self.tooltipWidth - Metrics.maxBarWidth / 2 : x + Metrics.maxBarWidth / 2)
                    .allowsHitTesting(false)
            }
        }
    }

    private func slotIndex(at x: CGFloat, proxy: ChartProxy) -> Int? {
        guard let date: Date = proxy.value(atX: x) else { return nil }
        return slots.indices.min {
            abs(center(of: slots[$0]).timeIntervalSince(date)) < abs(center(of: slots[$1]).timeIntervalSince(date))
        }
    }

    private func tooltip(_ slot: TrendsSlot) -> some View {
        let rows = series.indices.filter { slot.values[$0] > 0 }.sorted { slot.values[$0] > slot.values[$1] }
        return TooltipBox {
            Text(TrendsText.period(slot.start, bucket: bucket, calendar: .current))
                .foregroundStyle(Palette.textSecondary)
            HStack(spacing: 6) {
                Text(TrendsText.value(slot.total, metric: metric, money: money)).fontWeight(.semibold)
                Text("合计")
            }
            .foregroundStyle(Palette.textPrimary)
            ForEach(rows, id: \.self) { index in
                ModelValueLine(
                    model: series[index].info,
                    value: TrendsText.value(slot.values[index], metric: metric, money: money))
            }
        }
        .frame(width: Self.tooltipWidth, alignment: .leading)
    }
}

/// 提示框里的一行：颜色块、数值（加粗）、模型名称。
struct ModelValueLine: View {
    private static let swatch: CGFloat = 8

    let model: ModelInfo
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(Palette.color(for: model))
                .frame(width: Self.swatch, height: Self.swatch)
            Text(value).fontWeight(.semibold)
            Text(model.displayName)
        }
        .foregroundStyle(Palette.textPrimary)
        .lineLimit(1)
    }
}
