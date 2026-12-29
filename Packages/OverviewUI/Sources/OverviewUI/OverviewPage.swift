import Contracts
import DesignKit
import SwiftUI

/// 「总览」页：三家额度、测算与走势、运行情况与今日用量。
public struct OverviewPage: View {
    private let state: OverviewState
    private let actions: OverviewActions
    private let catalog: any ModelCatalog
    private var initialHover: Date?
    @State private var selectedVendor: AIVendor?
    @State private var selectedID: String?
    @State private var range: TrendRange
    @State private var showsTable: Bool

    private static let minColumnWidth: CGFloat = 400

    /// 创建页面。
    public init(state: OverviewState, actions: OverviewActions, catalog: any ModelCatalog) {
        self.init(state: state, actions: actions, catalog: catalog, range: .cycle)
    }

    /// 指定初始选择，供截图自查使用。
    init(
        state: OverviewState, actions: OverviewActions, catalog: any ModelCatalog, range: TrendRange,
        vendor: AIVendor? = nil, selectedID: String? = nil, showsTable: Bool = false, initialHover: Date? = nil
    ) {
        self.state = state
        self.actions = actions
        self.catalog = catalog
        self.initialHover = initialHover
        _selectedVendor = State(initialValue: vendor)
        _selectedID = State(initialValue: selectedID)
        _range = State(initialValue: range)
        _showsTable = State(initialValue: showsTable)
    }

    private var vendor: AIVendor { selectedVendor ?? VendorText.defaultVendor(state) }
    private var windows: [QuotaWindow] { state.windows(vendor) }
    private var defaultID: String? { OverviewText.defaultWindowID(windows, forecasts: state.forecasts) }

    private var selectedWindow: QuotaWindow? {
        windows.first { $0.id == selectedID } ?? windows.first { $0.id == defaultID }
    }

    /// 视图内容。
    public var body: some View {
        PageScaffold(title: "总览") {
            RefreshBar(
                takenAt: state.quotaTakenAt, now: state.now, isLoading: state.isLoadingQuota,
                refresh: actions.refreshQuota)
        } content: {
            Banners(ingest: state.ingest)
            VendorCards(state: state, selected: vendor) {
                selectedVendor = $0
                selectedID = nil
            }
            if let selectedWindow {
                PaceCard(state: state, window: selectedWindow, catalog: catalog)
                // 付费套餐没了以后，免费档的走势和其他额度没有参考价值。
                if !state.hasLapsedPlan(vendor) {
                    otherWindows
                    TrendCard(
                        state: state, window: selectedWindow, range: $range, showsTable: $showsTable,
                        initialHover: initialHover)
                }
            }
            EqualColumns(minWidth: Self.minColumnWidth) {
                RunningCard(snapshot: state.running, catalog: catalog, openRunning: actions.openRunning)
                TodayCard(state: state, catalog: catalog, openTrends: actions.openTrends)
            }
        }
    }

    /// 同一家的其他额度；上面的卡片已经显示主要的那一份。
    @ViewBuilder private var otherWindows: some View {
        let others = windows.filter { $0.id != defaultID }
        if !others.isEmpty {
            QuotaCards(
                title: "\(vendor.title) 的其他额度", state: state, windows: others, selectedID: selectedWindow?.id
            ) { id in
                selectedVendor = vendor
                selectedID = selectedID == id ? nil : id
            }
        }
    }
}

/// 工具区：更新时间和刷新按钮。
struct RefreshBar: View {
    let takenAt: Date?
    let now: Date
    let isLoading: Bool
    let refresh: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let takenAt {
                Text(OverviewText.updated(takenAt, now: now)).font(.system(size: 12))
                    .foregroundStyle(Palette.textSecondary)
            }
            Button(action: refresh) {
                ZStack {
                    Image(systemName: "arrow.clockwise").opacity(isLoading ? 0 : 1)
                    if isLoading { ProgressView().controlSize(.small).scaleEffect(0.8) }
                }
                .frame(width: 16, height: 16)
            }
            .disabled(isLoading)
            .help("立即刷新额度")
            .accessibilityLabel(isLoading ? "正在刷新额度" : "刷新额度")
        }
    }
}
