import Contracts
import DesignKit
import SwiftUI

/// 指标行：费用、Token、请求数、缓存命中率和缓存节省。
struct SummaryCard: View {
    private static let infoOffset: CGFloat = 54
    private static let costHelp = "按官方 API 价格折算，只用来比较用量；订阅用户不会按这个金额扣费"

    let state: TrendsState
    @Environment(\.money) private var money
    @State private var showsCostHelp = false

    var body: some View {
        let totals = state.totals
        let previous = state.previousTotals
        Card {
            HStack(alignment: .top, spacing: Metrics.gap) {
                StatTile("等价费用", value: money.text(totals.costUSD), note: costNote)
                    .overlay(alignment: .topLeading) { infoButton }
                StatTile(
                    "Token", value: Fmt.compact(Double(totals.tokens.total)),
                    note: compare(.tokens))
                StatTile("请求数", value: Fmt.count(totals.requests), note: compare(.requests))
                StatTile(
                    "缓存命中率", value: totals.tokens.cacheHitRate.map { Fmt.percent($0 * 100) } ?? "—",
                    note: TrendsText.hitRateComparison(
                        current: totals.tokens.cacheHitRate, previous: previous?.tokens.cacheHitRate,
                        range: state.query.range))
                StatTile(
                    "缓存节省", value: totals.cacheSavingsUSD > 0 ? money.text(totals.cacheSavingsUSD) : "—",
                    note: TrendsText.savingsNote(totals)
                )
                .help("缓存读取比普通输入便宜，减去缓存写入多花的部分")
            }
        }
    }

    private func compare(_ metric: UsageMetric) -> String? {
        TrendsText.comparison(
            current: TrendsText.amount(state.totals, metric: metric),
            previous: state.previousTotals.map { TrendsText.amount($0, metric: metric) }, range: state.query.range)
    }

    private var costNote: String? {
        let unpriced = state.totals.unpricedRequests
        let lines = [
            compare(.cost),
            unpriced > 0 ? "另有 \(Fmt.count(unpriced)) 次请求价格未知，\n未计入" : nil,
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private var infoButton: some View {
        Button {
            showsCostHelp.toggle()
        } label: {
            Image(systemName: "info.circle").font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
        }
        .buttonStyle(.plain)
        .help(Self.costHelp)
        .accessibilityLabel("等价费用说明")
        .accessibilityHint(Self.costHelp)
        .popover(isPresented: $showsCostHelp) {
            Text(Self.costHelp).font(.system(size: 12)).frame(width: 240).padding(12)
        }
        .padding(.leading, Self.infoOffset)
    }
}
