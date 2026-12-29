import Contracts
import DesignKit
import SwiftUI

/// 三家额度卡片上的文案。
enum VendorText {
    /// 先看哪一家：第一家有读数的；都没有时看第一家。
    static func defaultVendor(_ state: OverviewState) -> AIVendor {
        AIVendor.withQuota.first { !state.windows($0).isEmpty } ?? .claude
    }

    /// 重置前能不能用完，以及依据。
    static func answer(_ window: QuotaWindow, state: OverviewState) -> (title: String, detail: String?) {
        if let pace = state.paces[window.id], window.usedPercent < TrendMath.fullPercent, pace.resetsAt > state.now {
            return (PaceText.short(pace), PaceText.summary(pace))
        }
        let missing = OverviewText.missingPace(window, state: state)
        return (missing.title, missing.details.first)
    }

    /// 同一家其他额度里最紧张的一个快用完时的提示；都不紧张时为 nil。
    static func notice(besides shown: QuotaWindow, windows: [QuotaWindow], state: OverviewState) -> String? {
        let level = { (window: QuotaWindow) in OverviewText.level(window, state.forecasts[window.id]) }
        let others = windows.filter { $0.id != shown.id && level($0) >= .critical }
        guard let window = others.reversed().max(by: { level($0) < level($1) }) else { return nil }
        if level(window) == .exhausted { return "\(window.title)：已用完" }
        let isEarly = state.forecasts[window.id]?.exhaustsAt != nil
        return "\(window.title)：\(isEarly ? "会提前用完" : "快用完了")，还剩 \(Fmt.percent(window.remainingPercent))"
    }

    /// 读取失败的原因；手上还有旧读数时说明是什么时候的。
    static func problem(_ quota: VendorQuota, now: Date) -> String? {
        guard case .failed(let error) = quota.phase else { return nil }
        let reason = error.message
        return quota.snapshot.map { "\(reason)（现在显示的是\(Fmt.ago($0.takenAt, now: now))的读数）" } ?? reason
    }
}

/// 顶部的三张卡片：每家还剩多少、什么时候重置、能不能用完。
struct VendorCards: View {
    let state: OverviewState
    let selected: AIVendor
    let select: (AIVendor) -> Void

    private static let minCardWidth: CGFloat = 220

    var body: some View {
        EqualColumns(minWidth: Self.minCardWidth) {
            ForEach(AIVendor.withQuota) { vendor in
                VendorCard(vendor: vendor, state: state, isSelected: vendor == selected) { select(vendor) }
            }
        }
    }
}

/// 一家的额度卡片，整张可点。
struct VendorCard: View {
    let vendor: AIVendor
    let state: OverviewState
    let isSelected: Bool
    let select: () -> Void

    private static let swatch: CGFloat = 10

    private var window: QuotaWindow? {
        let windows = state.windows(vendor)
        let id = OverviewText.defaultWindowID(windows, forecasts: state.forecasts)
        return windows.first { $0.id == id }
    }

    var body: some View {
        Button(action: select) {
            Card {
                header
                if state.hasLapsedPlan(vendor) {
                    lapsed
                } else if let window {
                    figure(window)
                    meter(window)
                    detail(window)
                } else {
                    Text(emptyText).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .selectionBorder(isSelected)
            .contentShape(RoundedRectangle(cornerRadius: Metrics.radius))
        }
        .buttonStyle(.plain)
        .help("查看 \(vendor.title) 的测算和走势")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var header: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 3).fill(Palette.color(for: vendor))
                .frame(width: Self.swatch, height: Self.swatch).accessibilityHidden(true)
            Text(vendor.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.textPrimary)
            Spacer(minLength: 6)
            if let window, !state.hasLapsedPlan(vendor) {
                LevelBadge(OverviewText.level(window, state.forecasts[window.id])).fixedSize()
            }
        }
    }

    /// 付费套餐没了：不显示免费档的数字，免得当成还能用。
    private var lapsed: some View {
        VStack(alignment: .leading, spacing: 8) {
            warning(LapsedPlanText.title).font(.system(size: 13, weight: .semibold))
            Text(LapsedPlanText.advice).foregroundStyle(Palette.textSecondary)
            if let problem = VendorText.problem(state.quota(vendor), now: state.now) { warning(problem) }
        }
        .font(.system(size: 12))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func figure(_ window: QuotaWindow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("还剩").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                Text(Fmt.percent(window.remainingPercent)).font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Palette.textPrimary)
            }
            Text("\(window.title) · 已用 \(Fmt.percent(window.usedPercent))").font(.system(size: 12))
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private func meter(_ window: QuotaWindow) -> some View {
        let forecast = state.forecasts[window.id]
        return Meter(
            percent: window.usedPercent, level: OverviewText.level(window, forecast), pace: forecast?.evenPacePercent
        )
        .help("填充部分是已用的额度；竖线表示匀速使用时此刻应到的位置")
    }

    private func detail(_ window: QuotaWindow) -> some View {
        let answer = VendorText.answer(window, state: state)
        return VStack(alignment: .leading, spacing: 8) {
            let reset = OverviewText.resetLine(window, now: state.now)
            if !reset.isEmpty {
                AdaptiveLine(parts: reset, separator: " · ").foregroundStyle(Palette.textPrimary)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(answer.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                if let text = answer.detail { Text(text).foregroundStyle(Palette.textSecondary) }
            }
            if let notice = VendorText.notice(besides: window, windows: state.windows(vendor), state: state) {
                warning(notice)
            }
            if let problem = VendorText.problem(state.quota(vendor), now: state.now) { warning(problem) }
        }
        .font(.system(size: 12))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func warning(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10))
                .foregroundStyle(Palette.line(for: .critical)).accessibilityHidden(true)
            Text(text).foregroundStyle(Palette.textPrimary)
        }
    }

    private var emptyText: String {
        let quota = state.quota(vendor)
        if let problem = VendorText.problem(quota, now: state.now) { return problem }
        return quota.phase == .loading ? "正在读取额度，通常几秒钟就好" : "还没有读数，点右上角的刷新按钮读取一次"
    }
}

extension View {
    /// 选中的卡片加一圈描边。
    func selectionBorder(_ isSelected: Bool) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                .strokeBorder(Palette.textPrimary.opacity(isSelected ? 0.5 : 0), lineWidth: 1.5))
    }
}
