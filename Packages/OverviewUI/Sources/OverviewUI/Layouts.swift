import DesignKit
import SwiftUI

/// 等宽栅格：同一行高度一致，窄时自动换行。
struct EqualColumns: Layout {
    var minWidth: CGFloat
    var gap: CGFloat = Metrics.gap

    private static let fallbackWidth: CGFloat = 800

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? Self.fallbackWidth
        let heights = rowHeights(width: width, subviews: subviews).heights
        return CGSize(width: width, height: heights.reduce(0, +) + gap * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let grid = rowHeights(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for (row, height) in grid.heights.enumerated() {
            for column in 0..<grid.columns where row * grid.columns + column < subviews.count {
                let x = bounds.minX + CGFloat(column) * (grid.itemWidth + gap)
                subviews[row * grid.columns + column].place(
                    at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: grid.itemWidth, height: height))
            }
            y += height + gap
        }
    }

    private func rowHeights(
        width: CGFloat, subviews: Subviews
    ) -> (columns: Int, itemWidth: CGFloat, heights: [CGFloat]) {
        let columns = OverviewText.columnCount(items: subviews.count, width: width, minWidth: minWidth, gap: gap)
        let itemWidth = max(0, (width - gap * CGFloat(columns - 1)) / CGFloat(columns))
        let proposal = ProposedViewSize(width: itemWidth, height: nil)
        let heights = stride(from: 0, to: subviews.count, by: columns).map { first in
            (first..<min(subviews.count, first + columns))
                .map { subviews[$0].sizeThatFits(proposal).height }.max() ?? 0
        }
        return (columns, itemWidth, heights)
    }
}

/// 一行放得下就用「·」或逗号连起来，放不下就按段分行，不截断。
struct AdaptiveLine: View {
    let parts: [String]
    let separator: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(parts.joined(separator: separator)).lineLimit(1).fixedSize()
            VStack(alignment: .leading, spacing: 2) {
                ForEach(parts, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }
}
