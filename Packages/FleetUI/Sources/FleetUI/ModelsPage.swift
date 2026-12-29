import Contracts
import DesignKit
import SwiftUI

/// 「模型」页：各模型用量、默认模型与官方价目表。
public struct ModelsPage: View {
    private let state: ModelsState
    private let actions: ModelsActions
    private let catalog: any ModelCatalog
    private let initial: ModelsInitialView

    /// 创建页面。
    public init(state: ModelsState, actions: ModelsActions, catalog: any ModelCatalog) {
        self.init(state: state, actions: actions, catalog: catalog, initial: ModelsInitialView())
    }

    /// 带初始界面选择创建，供截图自查使用。
    package init(
        state: ModelsState, actions: ModelsActions, catalog: any ModelCatalog, initial: ModelsInitialView
    ) {
        self.state = state
        self.actions = actions
        self.catalog = catalog
        self.initial = initial
    }

    /// 视图内容。
    public var body: some View {
        PageScaffold(title: "模型") {
            RangeControl(range: state.range, isLoading: state.isLoading, setRange: actions.setRange)
        } content: {
            summary
            UsageTableCard(state: state, catalog: catalog, showUnused: initial.showUnused)
            DefaultModelCard(state: state, actions: actions, catalog: catalog, expanded: initial.showMoreVersions)
            PriceTableCard(models: state.catalog, includesOlder: initial.showUnused)
        }
    }

    private var summary: some View {
        let numbers = ModelsSummary(state: state)
        return HStack(spacing: Metrics.gap) {
            Card { StatTile("收录的模型", value: "\(numbers.available) 个", note: "四家有官方价格的型号") }
            Card { StatTile("用过的模型", value: "\(numbers.used) 个", note: "按右上角的时间范围") }
            Card { StatTile("正在运行的模型", value: "\(numbers.running) 个", note: "\(numbers.tasks) 个 Claude Code 任务") }
        }
    }
}

/// 页面打开时的界面选择。
package struct ModelsInitialView {
    var showMoreVersions: Bool
    var showUnused: Bool

    /// 逐项创建。
    package init(showMoreVersions: Bool = false, showUnused: Bool = false) {
        self.showMoreVersions = showMoreVersions
        self.showUnused = showUnused
    }
}

private struct RangeControl: View {
    let range: UsageRange
    let isLoading: Bool
    let setRange: (UsageRange) -> Void

    var body: some View {
        HStack(spacing: 8) {
            if isLoading { ProgressView().controlSize(.small).accessibilityLabel("正在加载") }
            Picker("时间范围", selection: Binding(get: { range }, set: setRange)) {
                ForEach(UsageRange.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
    }
}
