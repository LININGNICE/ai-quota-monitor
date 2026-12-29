import Contracts
import DesignKit
import SwiftUI

/// 同一家的其他额度，一排卡片。
struct QuotaCards: View {
    let title: String
    let state: OverviewState
    let windows: [QuotaWindow]
    let selectedID: String?
    let select: (String) -> Void

    private static let minCardWidth: CGFloat = 220

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.textSecondary)
            EqualColumns(minWidth: Self.minCardWidth) {
                ForEach(windows) { window in
                    QuotaCard(
                        window: window, forecast: state.forecasts[window.id], now: state.now,
                        isSelected: window.id == selectedID, select: { select(window.id) })
                }
            }
        }
    }
}

/// 单个窗口的额度卡片，整张可点。
struct QuotaCard: View {
    let window: QuotaWindow
    let forecast: QuotaForecast?
    let now: Date
    let isSelected: Bool
    let select: () -> Void

    private var level: QuotaLevel { OverviewText.level(window, forecast) }

    var body: some View {
        Button(action: select) {
            Card {
                CardHeader(window.title) { LevelBadge(level).fixedSize() }
                figure
                Meter(percent: window.usedPercent, level: level, pace: forecast?.evenPacePercent)
                    .help("竖线表示匀速使用时此刻应到的位置")
                detail
                Spacer(minLength: 0)
            }
            .selectionBorder(isSelected)
            .contentShape(RoundedRectangle(cornerRadius: Metrics.radius))
        }
        .buttonStyle(.plain)
        .help("查看\(window.title)的测算和走势")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var figure: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("还剩").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
            Text(Fmt.percent(window.remainingPercent)).font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Palette.textPrimary)
            Spacer(minLength: 6)
            Text("已用 \(Fmt.percent(window.usedPercent))").font(.system(size: 12))
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 6) {
            let reset = OverviewText.resetLine(window, now: now)
            if !reset.isEmpty {
                AdaptiveLine(parts: reset, separator: " · ").foregroundStyle(Palette.textSecondary)
            }
            AdaptiveLine(parts: OverviewText.prediction(window, forecast, now: now), separator: "，")
                .foregroundStyle(Palette.textPrimary)
        }
        .font(.system(size: 12))
    }
}
