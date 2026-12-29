import Contracts
import DesignKit
import SwiftUI

/// 「运行中」页：Claude Code 正在工作的模型、会话与子 Agent。
public struct RunningPage: View {
    private let state: RunningState
    private let actions: RunningActions
    private let catalog: any ModelCatalog
    private let initial: RunningInitialView

    /// 创建页面。
    public init(state: RunningState, actions: RunningActions, catalog: any ModelCatalog) {
        self.init(state: state, actions: actions, catalog: catalog, initial: RunningInitialView())
    }

    /// 带初始界面选择创建，供截图自查使用。
    package init(
        state: RunningState, actions: RunningActions, catalog: any ModelCatalog, initial: RunningInitialView
    ) {
        self.state = state
        self.actions = actions
        self.catalog = catalog
        self.initial = initial
    }

    /// 视图内容。
    public var body: some View {
        PageScaffold(title: "运行中") {
            toolbar
        } content: {
            if let snapshot = state.snapshot {
                content(snapshot)
            } else {
                Card {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("正在读取运行中的会话…").font(.system(size: 12))
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 40)
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Text("只统计 Claude Code").font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
                .help("Codex 和 Antigravity 没有提供正在运行的会话")
            if let snapshot = state.snapshot {
                Text("更新于\(Fmt.ago(snapshot.takenAt, now: state.now))")
                    .font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
            }
            Button(action: actions.refresh) { Image(systemName: "arrow.clockwise") }
                .help("立即刷新")
                .accessibilityLabel("立即刷新")
        }
    }

    @ViewBuilder
    private func content(_ snapshot: RunningSnapshot) -> some View {
        summary(RunningSummary(snapshot: snapshot))
        if snapshot.agents.isEmpty {
            Card {
                EmptyState(
                    symbol: "moon.zzz", title: "现在没有正在运行的 Claude Code 会话",
                    message: "开始一个会话后，它和它的子 Agent 会显示在这里。")
            }
        } else {
            ModelActivityCard(
                activities: ModelActivity.build(snapshot: snapshot, catalog: catalog),
                note: RunningText.unidentified(snapshot))
        }
        ConcurrencyCard(state: state, catalog: catalog, hovered: initial.hovered)
        if !snapshot.agents.isEmpty {
            SessionListCard(
                groups: SessionGroup.build(snapshot.agents), now: state.now, catalog: catalog,
                reveal: actions.revealProject, initial: initial)
        }
    }

    private func summary(_ numbers: RunningSummary) -> some View {
        HStack(alignment: .top, spacing: Metrics.gap) {
            tile("正在运行的模型", "\(numbers.models) 个", "不同的模型")
            tile("正在工作", "\(numbers.busy) 个", "\(numbers.busySessions) 个会话 · \(numbers.busySubagents) 个子 Agent")
            tile("等你处理", "\(numbers.waiting) 个", "需要你确认或回答")
            tile("长时间没有输出", "\(numbers.stalled) 个", "15 分钟以上")
        }
    }

    private func tile(_ label: String, _ value: String, _ note: String) -> some View {
        Card { StatTile(label, value: value, note: note) }
    }
}

/// 页面打开时的界面选择。
package struct RunningInitialView {
    var showIdle: Bool
    var expandAll: Bool
    var hovered: Date?

    /// 逐项创建。
    package init(showIdle: Bool = false, expandAll: Bool = false, hovered: Date? = nil) {
        self.showIdle = showIdle
        self.expandAll = expandAll
        self.hovered = hovered
    }
}
