import Contracts
import DesignKit
import SwiftUI

/// 使用时段热力图：7 天乘 24 小时。
struct HeatmapCard: View {
    let state: TrendsState
    let metric: UsageMetric
    let initialHover: Int?

    var body: some View {
        let busiest = TrendsText.busiest(state.heat, metric: metric)
        Card {
            CardHeader("使用时段", subtitle: busiest.map(TrendsText.busiestSentence) ?? "按星期和小时")
            if let busiest {
                HeatGrid(
                    cells: state.heat, maximum: TrendsText.amount(busiest.totals, metric: metric), metric: metric,
                    initialHover: initialHover)
                legend
            } else {
                EmptyState(symbol: "clock", title: "没有可显示的时段", message: "这段时间还没有记录。")
            }
        }
    }

    private var legend: some View {
        let steps: [Double] = [0, 0.25, 0.5, 0.75, 1]
        return HStack(spacing: 4) {
            Text("少")
            ForEach(steps, id: \.self) { step in
                HeatSwatch(opacity: TrendsText.heatOpacity(value: step, maximum: 1)).frame(width: 12, height: 12)
            }
            Text("多")
        }
        .font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .accessibilityHidden(true)
    }
}

/// 一个色块：0 用填充色，其余按深浅取单一色。
private struct HeatSwatch: View {
    let opacity: Double

    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(opacity > 0 ? Palette.sequential.opacity(opacity) : Palette.fill)
    }
}

/// 格子、坐标文字与悬停提示。
private struct HeatGrid: View {
    private static let days = 7
    private static let hours = 24
    private static let hourStep = 3
    private static let labelWidth: CGFloat = 30
    private static let cellHeight: CGFloat = 22
    private static let gap: CGFloat = 2
    private static let axisHeight: CGFloat = 18
    private static let tooltipWidth: CGFloat = 220

    let cells: [HeatCell]
    let maximum: Double
    let metric: UsageMetric
    @Environment(\.money) private var money
    @State private var hovered: Int?

    init(cells: [HeatCell], maximum: Double, metric: UsageMetric, initialHover: Int?) {
        self.cells = cells
        self.maximum = maximum
        self.metric = metric
        _hovered = State(initialValue: initialHover)
    }

    var body: some View {
        let values = Dictionary(
            cells.map { ($0.id, TrendsText.amount($0.totals, metric: metric)) }, uniquingKeysWith: +)
        GeometryReader { proxy in
            let step = (proxy.size.width - Self.labelWidth + Self.gap) / CGFloat(Self.hours)
            ZStack(alignment: .topLeading) {
                ForEach(0..<Self.days, id: \.self) { row in
                    Text(TrendsText.weekday(row + 1)).offset(y: top(row) + 4)
                    ForEach(0..<Self.hours, id: \.self) { hour in
                        cell(weekday: row + 1, hour: hour, values: values)
                            .frame(width: max(1, step - Self.gap), height: Self.cellHeight)
                            .offset(x: Self.labelWidth + CGFloat(hour) * step, y: top(row))
                    }
                }
                ForEach(Array(stride(from: 0, to: Self.hours, by: Self.hourStep)), id: \.self) { hour in
                    Text("\(hour)时").fixedSize()
                        .offset(x: Self.labelWidth + CGFloat(hour) * step, y: top(Self.days) + 2)
                }
                if let hovered {
                    tooltip(id: hovered, values: values, step: step, width: proxy.size.width)
                }
            }
            .font(.system(size: 10.5)).foregroundStyle(Palette.textSecondary)
        }
        .frame(height: top(Self.days) + Self.axisHeight)
    }

    private func top(_ row: Int) -> CGFloat { CGFloat(row) * (Self.cellHeight + Self.gap) }

    private func cell(weekday: Int, hour: Int, values: [Int: Double]) -> some View {
        let id = HeatCell(weekday: weekday, hour: hour, totals: UsageTotals()).id
        let value = values[id] ?? 0
        return HeatSwatch(opacity: TrendsText.heatOpacity(value: value, maximum: maximum))
            .overlay {
                if hovered == id {
                    RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.textPrimary, lineWidth: 1.5)
                }
            }
            .onHover { inside in
                if inside {
                    hovered = id
                } else if hovered == id {
                    hovered = nil
                }
            }
            .accessibilityElement()
            .accessibilityLabel(
                TrendsText.heatCell(weekday: weekday, hour: hour, value: value, metric: metric, money: money))
    }

    private func tooltip(id: Int, values: [Int: Double], step: CGFloat, width: CGFloat) -> some View {
        let weekday = id / 100
        let hour = id % 100
        let x = Self.labelWidth + CGFloat(hour) * step - Self.tooltipWidth / 2
        // 第一行的提示放在格子下方，其余放在上方。
        let y = weekday == 1 ? top(1) + 2 : top(weekday - 1) - 34
        return TooltipBox {
            Text(
                TrendsText.heatCell(
                    weekday: weekday, hour: hour, value: values[id] ?? 0, metric: metric, money: money)
            )
            .foregroundStyle(Palette.textPrimary).fixedSize()
        }
        .frame(width: Self.tooltipWidth)
        .offset(x: min(max(0, x), max(0, width - Self.tooltipWidth)), y: y)
        .allowsHitTesting(false)
    }
}
