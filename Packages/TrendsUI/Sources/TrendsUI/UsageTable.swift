import Contracts
import DesignKit
import SwiftUI

/// 主图数据的表格形式，新的在上。
struct UsageTable: View {
    private static let timeWidth: CGFloat = 134
    private static let minColumn: CGFloat = 58

    let series: [TrendsSeries]
    let slots: [TrendsSlot]
    let bucket: TimeBucket
    let metric: UsageMetric
    @Environment(\.money) private var money

    var body: some View {
        GeometryReader { proxy in
            let columns = CGFloat(series.count + 1)
            let width = max(Self.minColumn, (proxy.size.width - Self.timeWidth) / columns)
            ScrollView(.horizontal) {
                VStack(spacing: 0) {
                    row(time: "时间", values: series.map(\.info.displayName), total: "合计", width: width)
                        .foregroundStyle(Palette.textSecondary)
                    Rectangle().fill(Palette.axis).frame(height: 1)
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) { rows(width: width) }
                    }
                }
                .frame(width: Self.timeWidth + width * columns)
            }
        }
        .font(.system(size: 11.5).monospacedDigit())
    }

    private func rows(width: CGFloat) -> some View {
        ForEach(slots.filter { $0.total > 0 }.reversed()) { slot in
            row(
                time: TrendsText.period(slot.start, bucket: bucket, calendar: .current, showsWeekday: false),
                values: slot.values.map { $0 > 0 ? TrendsText.value($0, metric: metric, money: money) : "—" },
                total: TrendsText.value(slot.total, metric: metric, money: money), width: width
            )
            .foregroundStyle(Palette.textPrimary)
            Rectangle().fill(Palette.grid).frame(height: 1)
        }
    }

    private func row(time: String, values: [String], total: String, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text(time).frame(width: Self.timeWidth, alignment: .leading)
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                Text(value).frame(width: width, alignment: .trailing)
            }
            Text(total).fontWeight(.semibold).frame(width: width, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}
