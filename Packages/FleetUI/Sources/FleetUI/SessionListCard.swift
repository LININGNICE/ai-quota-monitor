import Contracts
import DesignKit
import SwiftUI

/// 会话列表：主会话一行，子 Agent 缩进在下面。
struct SessionListCard: View {
    let groups: [SessionGroup]
    let now: Date
    let catalog: any ModelCatalog
    let reveal: (String) -> Void
    @State private var showIdle: Bool
    @State private var expanded: Set<String>

    init(
        groups: [SessionGroup], now: Date, catalog: any ModelCatalog, reveal: @escaping (String) -> Void,
        initial: RunningInitialView
    ) {
        self.groups = groups
        self.now = now
        self.catalog = catalog
        self.reveal = reveal
        _showIdle = State(initialValue: initial.showIdle)
        _expanded = State(initialValue: initial.expandAll ? Set(groups.map(\.id)) : [])
    }

    var body: some View {
        let active = groups.filter { !$0.isIdle }
        let idle = groups.filter(\.isIdle)
        Card {
            CardHeader("会话列表")
            VStack(alignment: .leading, spacing: 0) {
                header
                ForEach(active) { group($0) }
                if !idle.isEmpty {
                    Hairline()
                    DisclosureButton(title: "\(idle.count) 个空闲会话", isExpanded: $showIdle)
                        .padding(.vertical, 9)
                    if showIdle {
                        ForEach(idle) { group($0) }
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: SessionColumns.spacing) {
            Text("状态").frame(width: SessionColumns.status, alignment: .leading)
            Text("任务").frame(maxWidth: .infinity, alignment: .leading)
            Text("模型").frame(width: SessionColumns.model, alignment: .leading)
            Text("已运行").frame(width: SessionColumns.duration, alignment: .trailing)
            Text("最近活动").frame(width: SessionColumns.activity, alignment: .trailing)
        }
        .font(.system(size: 11))
        .foregroundStyle(Palette.textSecondary)
        .padding(.bottom, 7)
    }

    @ViewBuilder
    private func group(_ group: SessionGroup) -> some View {
        let isExpanded = expanded.contains(group.id)
        Hairline()
        row(group.main)
        ForEach(group.shownSubagents(expanded: isExpanded)) { row($0) }
        if group.hiddenCount > 0 {
            Button(isExpanded ? "收起" : "再显示 \(group.hiddenCount) 个") {
                if isExpanded { expanded.remove(group.id) } else { expanded.insert(group.id) }
            }
            .buttonStyle(.link)
            .font(.system(size: 11.5))
            .padding(.leading, SessionColumns.indent + SessionColumns.status + SessionColumns.spacing)
            .padding(.bottom, 8)
        }
    }

    private func row(_ agent: RunningAgent) -> some View {
        AgentRow(agent: agent, model: agent.model.map { catalog.info(for: $0) }, now: now)
            .contextMenu { Button("在访达中显示项目") { reveal(agent.project) } }
            .accessibilityAction(named: "在访达中显示项目") { reveal(agent.project) }
    }
}

private enum SessionColumns {
    static let spacing: CGFloat = 10
    static let status: CGFloat = 106
    static let model: CGFloat = 102
    static let duration: CGFloat = 92
    static let activity: CGFloat = 72
    static let indent: CGFloat = 20
}

private struct AgentRow: View {
    let agent: RunningAgent
    let model: ModelInfo?
    let now: Date

    var body: some View {
        HStack(spacing: SessionColumns.spacing) {
            if !agent.isMain {
                Image(systemName: "arrow.turn.down.right").font(.system(size: 10))
                    .foregroundStyle(Palette.textSecondary)
                    .frame(width: SessionColumns.indent - SessionColumns.spacing)
                    .accessibilityHidden(true)
            }
            StatusLabel(status: agent.status).frame(width: SessionColumns.status, alignment: .leading)
            titleBlock.frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if let model {
                    ModelLabel(model)
                } else {
                    Text("还没开始").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                }
            }
            .frame(width: SessionColumns.model, alignment: .leading)
            time(agent.startedAt.map { Fmt.duration(now.timeIntervalSince($0)) }, width: SessionColumns.duration)
            time(agent.lastActivity.map { Fmt.ago($0, now: now) }, width: SessionColumns.activity)
        }
        .padding(.vertical, agent.isMain ? 8 : 5)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            // 标题和类型标签放不下一行时，标签换到下一行，把宽度让给标题。
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    title.fixedSize()
                    typeTag
                }
                VStack(alignment: .leading, spacing: 2) {
                    title
                    typeTag
                }
            }
            if agent.isMain {
                Text(Fmt.project(agent.project)).font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
                    .lineLimit(1).help(agent.project)
            }
        }
    }

    private var title: some View {
        Text(agent.title).font(.system(size: 12.5, weight: agent.isMain ? .semibold : .regular))
            .foregroundStyle(Palette.textPrimary).lineLimit(1).truncationMode(.tail).help(agent.title)
    }

    @ViewBuilder
    private var typeTag: some View {
        if let type = agent.agentType {
            Text(type).font(.system(size: 10.5)).foregroundStyle(Palette.textSecondary).lineLimit(1)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Palette.fill, in: Capsule())
                .fixedSize()
        }
    }

    private func time(_ text: String?, width: CGFloat) -> some View {
        Text(text ?? "–").font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Palette.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.85).frame(width: width, alignment: .trailing)
    }
}

private struct StatusLabel: View {
    let status: AgentStatus

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: status.symbol).foregroundStyle(tint)
            Text(status.title).foregroundStyle(Palette.textPrimary).lineLimit(1)
        }
        .font(.system(size: 11.5, weight: .medium))
    }

    private var tint: Color {
        switch status {
        case .busy: Palette.line(for: .comfortable)
        case .waiting: Palette.line(for: .tight)
        case .stalled: Palette.line(for: .critical)
        case .idle: Palette.textSecondary
        }
    }
}
