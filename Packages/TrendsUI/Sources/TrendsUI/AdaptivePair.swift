import SwiftUI

/// 两个子视图：够宽时左右并排且等高，否则上下排列。
struct AdaptivePair: Layout {
    let threshold: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? threshold
        let frames = arrange(width: width, subviews: subviews)
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(width: bounds.width, subviews: subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let sideBySide = width >= threshold && subviews.count > 1
        let itemWidth = sideBySide ? (width - spacing) / 2 : width
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)).height }
        if sideBySide {
            let height = heights.max() ?? 0
            return heights.indices.map {
                CGRect(x: CGFloat($0) * (itemWidth + spacing), y: 0, width: itemWidth, height: height)
            }
        }
        var top: CGFloat = 0
        return heights.map { height in
            defer { top += height + spacing }
            return CGRect(x: 0, y: top, width: itemWidth, height: height)
        }
    }
}
