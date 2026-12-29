import Contracts
import DesignKit
import SwiftUI

/// 今天的用量与各家占比。
struct TodayCard: View {
    let state: OverviewState
    let catalog: any ModelCatalog
    let openTrends: () -> Void
    @Environment(\.money) private var money

    var body: some View {
        Card {
            CardHeader("今天") {
                Button("查看走势", action: openTrends).controlSize(.small)
            }
            if let today = state.today, today.requests > 0 {
                tiles(today)
                let shares = OverviewText.shares(state.todayByModel, catalog: catalog)
                if !shares.isEmpty {
                    ShareBar(slices: shares)
                }
            } else {
                Text(state.today == nil ? "正在统计今天的用量" : "今天还没有用量")
                    .font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func tiles(_ today: UsageTotals) -> some View {
        let yesterday = state.yesterdaySameTime
        return HStack(alignment: .top, spacing: 12) {
            StatTile(
                "等价费用", value: money.text(today.costUSD),
                note: OverviewText.comparison(today: today.costUSD, yesterday: yesterday?.costUSD)
            )
            .overlay(alignment: .topLeading) { costInfo }
            StatTile(
                "Token", value: Fmt.compact(Double(today.tokens.total)),
                note: OverviewText.comparison(
                    today: Double(today.tokens.total), yesterday: yesterday.map { Double($0.tokens.total) }))
            StatTile(
                "请求数", value: Fmt.count(today.requests),
                note: OverviewText.comparison(
                    today: Double(today.requests), yesterday: yesterday.map { Double($0.requests) }))
        }
    }

    /// 用隐藏的同款文字占位，让说明图标正好排在「等价费用」右边。
    private var costInfo: some View {
        HStack(spacing: 4) {
            Text("等价费用").font(.system(size: 12)).hidden().accessibilityHidden(true)
            CostInfoButton()
        }
    }
}

/// 费用口径说明。
struct CostInfoButton: View {
    @State private var isShown = false

    private static let explanation = "按官方 API 价格折算，只用来比较用量；订阅用户不会按这个金额扣费"

    var body: some View {
        Button {
            isShown.toggle()
        } label: {
            Image(systemName: "info.circle").font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
        }
        .buttonStyle(.plain)
        .help(Self.explanation)
        .accessibilityLabel("费用说明")
        .popover(isPresented: $isShown) {
            Text(Self.explanation).font(.system(size: 12)).padding(12).frame(width: 240)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 费用占比条和图例。
struct ShareBar: View {
    let slices: [ShareSlice]

    private static let height: CGFloat = 8
    private static let gap: CGFloat = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { proxy in
                let available = max(0, proxy.size.width - Self.gap * CGFloat(slices.count - 1))
                HStack(spacing: Self.gap) {
                    ForEach(slices) { slice in
                        Rectangle().fill(Palette.color(for: slice.model)).frame(width: available * slice.share)
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: Self.height)
            .accessibilityHidden(true)
            FlowLayout(spacing: 14) {
                ForEach(slices) { slice in
                    HStack(spacing: 5) {
                        ModelLabel(slice.model, size: 11.5)
                        Text(Fmt.share(slice.share)).font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
