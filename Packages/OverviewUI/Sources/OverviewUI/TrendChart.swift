import Charts
import Contracts
import DesignKit
import SwiftUI

/// 走势图的线型。
enum TrendStroke {
    static let official = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
    static let estimated = StrokeStyle(lineWidth: 2, lineJoin: .round, dash: [6, 4])
    static let projection = StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.1, 5])
    static let target = StrokeStyle(lineWidth: 1.5, dash: [4, 4])
}

/// 额度走势图。
struct TrendChart: View {
    let data: TrendData
    let level: QuotaLevel
    let now: Date
    @State private var hover: Date?

    private static let labelSpace: CGFloat = 92
    private static let edgeSpace: CGFloat = 14
    private static let tickSpacing: CGFloat = 90
    private static let pointSpacing: CGFloat = 2
    private static let denseResets = 20

    init(data: TrendData, level: QuotaLevel, now: Date, initialHover: Date? = nil) {
        self.data = data
        self.level = level
        self.now = now
        _hover = State(initialValue: initialHover)
    }

    private var color: Color { Palette.line(for: level) }

    var body: some View {
        GeometryReader { proxy in
            chart(width: proxy.size.width)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("额度走势图，详细数值可切换到表格查看")
    }

    private func chart(width: CGFloat) -> some View {
        let span = data.domain.upperBound.timeIntervalSince(data.domain.lowerBound)
        let bucket = span / Double(max(1, width / Self.pointSpacing))
        let ticks = AxisMath.ticks(data.domain, maxCount: Int(width / Self.tickSpacing))
        return Chart {
            resetMarks
            ForEach(data.segments) { segment in
                marks(segment, samples: TrendMath.thinned(segment.samples, bucket: bucket))
            }
            if data.showsFuture { futureMarks }
            hoverMarks
        }
        .chartXScale(
            domain: data.domain,
            range: .plotDimension(startPadding: 0, endPadding: data.showsFuture ? Self.labelSpace : Self.edgeSpace)
        )
        .chartYScale(domain: 0...data.yMax, range: .plotDimension(startPadding: 0, endPadding: Self.edgeSpace))
        .chartXAxis { xAxis(ticks) }
        .chartYAxis { yAxis }
        .chartLegend(.hidden)
        .chartOverlay { TrendOverlay(chart: $0, data: data, now: now, hover: $hover) }
    }

    @ChartContentBuilder private var resetMarks: some ChartContent {
        ForEach(data.resets, id: \.self) { date in
            RuleMark(x: .value("重置", date))
                .foregroundStyle(data.resets.count > Self.denseResets ? Palette.grid : Palette.axis)
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
    }

    @ChartContentBuilder
    private func marks(_ segment: TrendSegment, samples: [QuotaSample]) -> some ChartContent {
        let official = segment.source == .official
        let series = PlottableValue.value("段", segment.id)
        ForEach(samples) { sample in
            if official {
                AreaMark(
                    x: .value("时间", sample.at), y: .value("已用", sample.usedPercent), series: series,
                    stacking: .unstacked
                )
                .foregroundStyle(color.opacity(0.1))
            }
            LineMark(x: .value("时间", sample.at), y: .value("已用", sample.usedPercent), series: series)
                .foregroundStyle(color)
                .lineStyle(official ? TrendStroke.official : TrendStroke.estimated)
        }
        if samples.count == 1, let only = samples.first {
            PointMark(x: .value("时间", only.at), y: .value("已用", only.usedPercent))
                .foregroundStyle(color).symbolSize(20)
        }
    }

    @ChartContentBuilder private var futureMarks: some ChartContent {
        if let target = data.target {
            line("目标", from: (target.from, target.fromPercent), to: (target.to, target.toPercent))
                .foregroundStyle(Palette.textSecondary).lineStyle(TrendStroke.target)
        }
        if let projection = data.projection {
            line("预测", from: (projection.from, projection.fromPercent), to: (projection.to, projection.toPercent))
                .foregroundStyle(color).lineStyle(TrendStroke.projection)
            PointMark(x: .value("时间", projection.to), y: .value("已用", projection.toPercent))
                .foregroundStyle(color).symbolSize(36)
        }
        RuleMark(x: .value("现在", now)).foregroundStyle(Palette.textSecondary.opacity(0.6))
            .lineStyle(StrokeStyle(lineWidth: 1))
    }

    private func line(_ name: String, from: (Date, Double), to: (Date, Double)) -> some ChartContent {
        ForEach([from, to], id: \.0) { point in
            LineMark(x: .value("时间", point.0), y: .value("已用", point.1), series: .value("段", name))
        }
    }

    @ChartContentBuilder private var hoverMarks: some ChartContent {
        if let sample = hover.flatMap({ TrendMath.nearest(data.samples, to: $0) }) {
            RuleMark(x: .value("时间", sample.at)).foregroundStyle(Palette.textSecondary)
                .lineStyle(StrokeStyle(lineWidth: 1))
            PointMark(x: .value("时间", sample.at), y: .value("已用", sample.usedPercent))
                .foregroundStyle(color).symbolSize(50)
        }
    }

    private func xAxis(_ ticks: [TimeTick]) -> some AxisContent {
        AxisMarks(values: ticks.map(\.date)) { value in
            AxisTick().foregroundStyle(Palette.axis)
            AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
                if let date = value.as(Date.self), let tick = ticks.first(where: { $0.date == date }) {
                    Text(tick.label).font(.system(size: 11)).foregroundStyle(Palette.textSecondary).fixedSize()
                }
            }
        }
    }

    private var yAxis: some AxisContent {
        AxisMarks(position: .leading, values: Array(stride(from: 0.0, through: data.yMax, by: 25))) { value in
            AxisGridLine().foregroundStyle(Palette.grid)
            AxisValueLabel {
                if let percent = value.as(Double.self) {
                    Text(Fmt.percent(percent)).font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
                }
            }
        }
    }
}

/// 图例：只列出实际画出的线型。
struct TrendLegend: View {
    let data: TrendData
    let level: QuotaLevel

    var body: some View {
        let color = Palette.line(for: level)
        FlowLayout(spacing: 16) {
            if data.hasOfficial { item("官方读数", color, TrendStroke.official) }
            if data.hasEstimated { item("按本机记录估算", color, TrendStroke.estimated) }
            if data.projection != nil { item("照现在的速度", color, TrendStroke.projection) }
            if data.target != nil { item("刚好用完需要的速度", Palette.textSecondary, TrendStroke.target) }
        }
    }

    private func item(_ title: String, _ color: Color, _ stroke: StrokeStyle) -> some View {
        HStack(spacing: 6) {
            Path { path in
                path.move(to: CGPoint(x: 1, y: 2))
                path.addLine(to: CGPoint(x: 21, y: 2))
            }
            .stroke(color, style: stroke)
            .frame(width: 22, height: 4)
            Text(title).font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}
