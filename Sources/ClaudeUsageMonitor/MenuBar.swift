import Contracts
import DesignKit
import SwiftUI

extension OverviewState {
    /// 菜单栏显示的窗口：用户指定的，或各家里当前最紧张的一个。
    func highlightedWindow(preferredID: String) -> QuotaWindow? {
        if let preferred = windows.first(where: { $0.id == preferredID }) { return preferred }
        // 已经过了重置时间的是旧读数，例如很久没登录的那一家；付费套餐没了的一家先不用。有别的可选时都不看。
        let current = windows.filter { window in
            !hasLapsedPlan(window.vendor) && (window.resetsAt.map { $0 > now } ?? true)
        }
        return (current.isEmpty ? windows : current).max { left, right in
            let levels = (level(of: left), level(of: right))
            return levels.0 == levels.1 ? left.usedPercent < right.usedPercent : levels.0 < levels.1
        }
    }

    /// 某个窗口的松紧程度。
    func level(of window: QuotaWindow) -> QuotaLevel { forecasts[window.id]?.level ?? .comfortable }
}

extension QuotaWindow {
    /// 菜单栏上的简称：只统计某个系列时用系列名，否则用这一家的名称。
    var shortName: String {
        if let family { return family.title }
        return pool == .geminiThirdParty ? vendor.toolName : vendor.title
    }
}

/// 菜单栏上的图标与数字。
struct MenuBarLabel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            if !text.isEmpty { Text(text) }
        }
        .accessibilityLabel("AI 额度 \(text)")
    }

    private var window: QuotaWindow? { model.overview.highlightedWindow(preferredID: settings.menuBarWindowID) }

    private var symbol: String {
        guard let window else { return Page.overview.symbol }
        return switch model.overview.level(of: window) {
        case .comfortable: "gauge.with.dots.needle.33percent"
        case .tight: "gauge.with.dots.needle.67percent"
        case .critical: "gauge.with.dots.needle.100percent"
        case .exhausted: QuotaLevel.exhausted.symbol
        }
    }

    private var text: String {
        let percent = window.map { "\($0.shortName) \(Fmt.percent($0.usedPercent))" } ?? "–"
        switch settings.menuBarStyle {
        case .icon: return ""
        case .percent: return percent
        case .percentAndRunning:
            let busy = model.overview.running?.busy.count ?? 0
            return busy > 0 ? "\(percent) · \(busy)" : percent
        case .remaining:
            guard let window else { return percent }
            let left = "\(window.shortName) 剩 \(Fmt.percent(window.remainingPercent))"
            return window.resetsAt.map { "\(left) · \(Fmt.countdown($0.timeIntervalSince(model.overview.now)))" }
                ?? left
        }
    }
}

/// 点击菜单栏图标后弹出的面板。
struct MenuBarPanel: View {
    private static let width: CGFloat = 332

    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.money) private var money

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            ForEach(AIVendor.withQuota) { VendorSection(vendor: $0, state: model.overview) }
            Divider()
            runningSection
            Divider()
            defaultModelSection
            if let today = model.overview.today {
                Divider()
                HStack {
                    Text("今天").foregroundStyle(Palette.textSecondary)
                    Spacer()
                    Text("等价 \(money.text(today.costUSD)) · \(Fmt.count(today.requests)) 次请求")
                }
                .font(.system(size: 12))
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: Self.width)
        .foregroundStyle(Palette.textPrimary)
        .onAppear { model.reloadDefaultModel() }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("AI 额度").font(.system(size: 14, weight: .semibold))
                if let takenAt = model.overview.quotaTakenAt {
                    Text("更新于\(Fmt.ago(takenAt, now: max(model.overview.now, takenAt)))")
                        .font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
                }
            }
            Spacer()
            Button {
                Task { await model.refreshQuota() }
            } label: {
                if model.overview.isLoadingQuota {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(.borderless).disabled(model.overview.isLoadingQuota)
            .help("立即刷新额度").accessibilityLabel("立即刷新额度")
        }
    }

    @ViewBuilder private var runningSection: some View {
        let counts = model.overview.running?.busyByModel ?? [:]
        let busy = model.overview.running?.busy.count ?? 0
        HStack {
            Text("Claude Code 正在运行").foregroundStyle(Palette.textSecondary)
            Spacer()
            Text(busy == 0 ? "没有任务" : "\(busy) 个任务")
        }
        .font(.system(size: 12))
        ForEach(counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }, id: \.key) { id, count in
            HStack {
                ModelLabel(model.services.catalog.info(for: id))
                Spacer()
                Text("\(count)").font(.system(size: 12, weight: .medium)).monospacedDigit()
            }
        }
        if let text = model.overview.running.flatMap(RunningText.unidentified) {
            Text(text).font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
        }
    }

    @ViewBuilder private var defaultModelSection: some View {
        HStack {
            Text("Claude 默认模型").foregroundStyle(Palette.textSecondary).fixedSize()
            Spacer()
            Picker("默认模型", selection: defaultModel) {
                ForEach(defaultModelOptions) { Text($0.title).tag($0.value) }
            }
            .labelsHidden().pickerStyle(.menu).fixedSize()
        }
        .font(.system(size: 12))
        .help("Claude Code 的默认模型，只影响之后新开的会话")
        if case .failed(let error) = model.models.switchPhase {
            Label(error.message, systemImage: "exclamationmark.triangle")
                .font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var defaultModel: Binding<String?> {
        Binding(get: { model.models.defaultModel?.value }, set: model.setDefaultModel)
    }

    /// 设置文件里手动填写的值不在可选项里，也要能显示。
    private var defaultModelOptions: [DefaultModelOption] {
        let options = model.models.options
        guard let value = model.models.defaultModel?.value, !options.contains(where: { $0.value == value }) else {
            return options
        }
        return options + [DefaultModelOption(value: value, title: value, detail: "", modelID: nil)]
    }

    private var footer: some View {
        HStack {
            Button("打开主窗口") {
                openWindow(id: MonitorApp.mainWindowID)
                NSApp.activate()
            }
            .buttonStyle(.borderedProminent)
            Spacer()
            SettingsLink { Image(systemName: "gearshape") }
                .buttonStyle(.borderless).help("设置").accessibilityLabel("设置")
            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless).help("退出 \(MonitorApp.name)").accessibilityLabel("退出")
        }
    }
}

/// 面板里的一家：主要额度完整显示，其他额度各占一行。
private struct VendorSection: View {
    private static let swatch: CGFloat = 9

    let vendor: AIVendor
    let state: OverviewState

    private var windows: [QuotaWindow] { state.windows(vendor) }
    private var main: QuotaWindow? { windows.first(where: \.isPrimary) ?? windows.first }
    private var isLapsed: Bool { state.hasLapsedPlan(vendor) }

    /// 从没用过的 Antigravity 第三方额度不占地方。
    private var others: [QuotaWindow] {
        windows.filter { $0.id != main?.id && ($0.usedPercent > 0 || $0.pool != .geminiThirdParty) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2.5).fill(Palette.color(for: vendor))
                    .frame(width: Self.swatch, height: Self.swatch).accessibilityHidden(true)
                Text(vendor.title).font(.system(size: 12.5, weight: .semibold))
                Spacer()
                if let main, !isLapsed { LevelBadge(state.level(of: main)) }
            }
            if isLapsed {
                Text(LapsedPlanText.title).font(.system(size: 12, weight: .semibold))
                Text(LapsedPlanText.advice).font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let main {
                MainQuotaRow(window: main, state: state)
                ForEach(others) { OtherQuotaRow(window: $0, state: state) }
            }
            if let message {
                Text(message).font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var message: String? {
        let quota = state.quota(vendor)
        switch quota.phase {
        case .failed(let error): return error.message
        case .loading: return main == nil ? "正在读取额度，通常几秒钟就好…" : nil
        case .idle: return main == nil ? "还没有读数" : nil
        }
    }
}

/// 一家的主要额度：剩余、进度、重置时间，以及能不能用完。
private struct MainQuotaRow: View {
    let window: QuotaWindow
    let state: OverviewState

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.title).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                Spacer()
                Text("剩 \(Fmt.percent(window.remainingPercent))").font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
            }
            Meter(
                percent: window.usedPercent, level: state.level(of: window),
                pace: state.forecasts[window.id]?.evenPacePercent, height: 6)
            Text(resetText).font(.system(size: 11.5))
            if let summary {
                Text(summary).font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var summary: String? {
        guard let pace = state.paces[window.id], window.usedPercent < 100, pace.resetsAt > state.now else { return nil }
        return PaceText.summary(pace)
    }

    private var resetText: String {
        guard let reset = window.resetsAt else { return "还没开始使用" }
        guard reset > state.now else { return "已重置，正在等待新读数" }
        return "\(Fmt.duration(reset.timeIntervalSince(state.now)))后重置 · \(Fmt.moment(reset, now: state.now))"
    }
}

/// 一家的其他额度，只占一行；快用完时带上标记。
private struct OtherQuotaRow: View {
    let window: QuotaWindow
    let state: OverviewState

    var body: some View {
        let level = state.level(of: window)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(window.pool == .geminiThirdParty ? "\(period) · Claude 和 GPT 模型" : window.title)
                .foregroundStyle(Palette.textSecondary)
            Spacer(minLength: 4)
            if level >= .critical {
                Image(systemName: level.symbol).foregroundStyle(Palette.line(for: level))
                    .accessibilityLabel(level.title)
            }
            Text(detail).monospacedDigit().fixedSize()
        }
        .font(.system(size: 11.5))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private var period: String { window.duration > QuotaWindow.sessionDuration ? "本周" : "5 小时" }

    private var detail: String {
        let left = "剩 \(Fmt.percent(window.remainingPercent))"
        guard let reset = window.resetsAt, reset > state.now else { return left }
        return "\(left) · \(Fmt.countdown(reset.timeIntervalSince(state.now)))"
    }
}
