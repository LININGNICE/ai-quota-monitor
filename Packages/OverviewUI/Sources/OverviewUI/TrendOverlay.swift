import Charts
import Contracts
import DesignKit
import SwiftUI

/// 图上的文字标注、悬停响应和提示框。
struct TrendOverlay: View {
    let chart: ChartProxy
    let data: TrendData
    let now: Date
    @Binding var hover: Date?

    private static let fontSize: CGFloat = 11
    private static let labelGap = 15.0
    private static let tooltipWidth: CGFloat = 140
    private static let tooltipHeight: CGFloat = 68

    var body: some View {
        GeometryReader { proxy in
            if let anchor = chart.plotFrame {
                let plot = proxy[anchor]
                ZStack(alignment: .topLeading) {
                    hoverArea(plot)
                    if data.showsFuture { labels(plot) }
                    tooltip(plot)
                }
            }
        }
    }

    private func hoverArea(_ plot: CGRect) -> some View {
        Rectangle().fill(.clear).contentShape(Rectangle())
            .frame(width: plot.width, height: plot.height)
            .offset(x: plot.minX, y: plot.minY)
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point): hover = chart.value(atX: point.x, as: Date.self)
                case .ended: hover = nil
                }
            }
    }

    private func point(_ date: Date, _ percent: Double, _ plot: CGRect) -> CGPoint? {
        guard let x = chart.position(forX: date), let y = chart.position(forY: percent) else { return nil }
        return CGPoint(x: plot.minX + x, y: plot.minY + y)
    }

    /// 标签文字与期望位置。
    private func wanted(_ plot: CGRect) -> [(text: String, place: PlacedLabel)] {
        var result: [(String, PlacedLabel)] = []
        let add = { (text: String, at: CGPoint, shift: CGFloat) in
            let width = Double(Self.width(text))
            result.append((text, PlacedLabel(x: Double(at.x) + 8 + width / 2, y: Double(at.y + shift), width: width)))
        }
        if let end = data.projection, let at = point(end.to, end.toPercent, plot) {
            let text =
                end.exhausts
                ? "\(Fmt.moment(end.to, now: now)) 用完" : "重置时约 \(Fmt.percent(end.toPercent))"
            // 用完的点在最上沿，文字放到线的上方，避免和「刚好用完」的线重叠。
            add(text, at, end.exhausts ? -12 : 0)
        }
        if let target = data.target, let at = point(target.to, target.toPercent, plot) { add("刚好用完", at, 0) }
        return result
    }

    private static func width(_ text: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    private func labels(_ plot: CGRect) -> some View {
        let items = wanted(plot)
        let placed = AxisMath.separated(items.map(\.place), gap: Self.labelGap, bottom: Double(plot.maxY))
        return ZStack(alignment: .topLeading) {
            ForEach(Array(zip(items, placed).enumerated()), id: \.offset) { _, pair in
                label(pair.0.text).position(x: pair.1.x, y: pair.1.y)
            }
            if let at = point(now, 0, plot) {
                nowLabel(at, plot)
            }
        }
        .allowsHitTesting(false)
    }

    /// 「现在」平时在竖线左边靠下；周期刚开始时左边放不下，改到右上角。
    private func nowLabel(_ at: CGPoint, _ plot: CGRect) -> some View {
        let offset = Self.width("现在") / 2 + 5
        let fits = at.x - offset * 2 >= plot.minX
        return label("现在").position(x: at.x + (fits ? -offset : offset), y: fits ? plot.maxY - 9 : plot.minY + 9)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: Self.fontSize, weight: .medium)).foregroundStyle(Palette.textSecondary)
            .fixedSize()
    }

    @ViewBuilder
    private func tooltip(_ plot: CGRect) -> some View {
        if let sample = hover.flatMap({ TrendMath.nearest(data.samples, to: $0) }),
            let at = point(sample.at, sample.usedPercent, plot)
        {
            let onLeft = at.x + Self.tooltipWidth + 12 > plot.maxX
            let top = at.y < plot.midY ? plot.maxY - Self.tooltipHeight - 8 : plot.minY + 8
            TooltipBox {
                Text(Fmt.moment(sample.at, now: now)).foregroundStyle(Palette.textSecondary)
                Text("已用 \(Fmt.percent(sample.usedPercent))").fontWeight(.semibold)
                    .foregroundStyle(Palette.textPrimary)
                Text(sample.source.title).foregroundStyle(Palette.textSecondary)
            }
            .frame(width: Self.tooltipWidth, alignment: onLeft ? .trailing : .leading)
            .offset(x: onLeft ? at.x - Self.tooltipWidth - 12 : at.x + 12, y: top)
            .allowsHitTesting(false)
        }
    }
}
