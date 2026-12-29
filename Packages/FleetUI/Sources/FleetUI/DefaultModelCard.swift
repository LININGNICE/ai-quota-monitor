import Contracts
import DesignKit
import SwiftUI

/// 默认模型卡片。
struct DefaultModelCard: View {
    let state: ModelsState
    let actions: ModelsActions
    let catalog: any ModelCatalog
    @State private var expanded: Bool
    @State private var width: CGFloat = 0
    @State private var pending: DefaultModelOption?

    init(state: ModelsState, actions: ModelsActions, catalog: any ModelCatalog, expanded: Bool) {
        self.state = state
        self.actions = actions
        self.catalog = catalog
        let more = DefaultModelLayout.split(state.options).more
        let currentIsHidden = more.contains { DefaultModelLayout.isCurrent($0, current: state.defaultModel) }
        _expanded = State(initialValue: expanded || currentIsHidden)
    }

    private var isSwitching: Bool { state.switchPhase == .loading }

    var body: some View {
        let options = DefaultModelLayout.split(state.options)
        Card {
            CardHeader("Claude Code 默认模型", subtitle: "只影响之后新开的会话。已打开的会话、启动时指定的模型、项目自己的设置优先") {
                if isSwitching {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("正在修改…").font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            if state.defaultModel == nil {
                notice("读取不到当前设置", "仍然可以在下面选择一个默认模型。")
            }
            if case .failed(let error) = state.switchPhase { notice(error.title, error.suggestion) }
            VStack(alignment: .leading, spacing: 12) {
                grid(
                    options.primary,
                    custom: DefaultModelLayout.customValue(current: state.defaultModel, options: state.options))
                if !options.more.isEmpty {
                    DisclosureButton(title: "更多版本（\(options.more.count) 个固定版本）", isExpanded: $expanded)
                    if expanded { grid(options.more, custom: nil) }
                }
            }
            .readWidth(into: $width)
            .disabled(isSwitching)
            .opacity(isSwitching ? 0.6 : 1)
        }
        .confirmationDialog(
            pending.map(confirmTitle) ?? "",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending
        ) { option in
            Button(option.value == nil ? "跟随官方默认" : "改为 \(option.title)") {
                actions.setDefaultModel(option.value)
            }
            Button("取消", role: .cancel) {}
        } message: { option in
            Text(
                option.value == nil
                    ? "会删除 ~/.claude/settings.json 里的 model 一项。"
                    : "会修改 ~/.claude/settings.json 的 model 一项。")
        }
    }

    private func confirmTitle(_ option: DefaultModelOption) -> String {
        option.value == nil ? "改为跟随官方默认？" : "把默认模型改为 \(option.title)？"
    }

    private func grid(_ options: [DefaultModelOption], custom: String?) -> some View {
        let item = GridItem(.flexible(), spacing: DefaultModelLayout.spacing, alignment: .top)
        let columns = Array(repeating: item, count: DefaultModelLayout.columns(for: width))
        return LazyVGrid(columns: columns, spacing: DefaultModelLayout.spacing) {
            if let custom {
                OptionTile(
                    title: "自定义：\(custom)", detail: "设置文件里手动填写的值",
                    model: state.defaultModel?.resolvedModelID.map { catalog.info(for: $0) }, isCurrent: true)
            }
            ForEach(options) { option in
                let isCurrent = DefaultModelLayout.isCurrent(option, current: state.defaultModel)
                Button {
                    if !isCurrent { pending = option }
                } label: {
                    OptionTile(
                        title: option.title, detail: option.detail,
                        model: option.modelID.map { catalog.info(for: $0) }, isCurrent: isCurrent)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
    }

    private func notice(_ title: String, _ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.line(for: .critical))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Text(message).font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Palette.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct OptionTile: View {
    let title: String
    let detail: String
    let model: ModelInfo?
    let isCurrent: Bool
    @Environment(\.money) private var money

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let model {
                    RoundedRectangle(cornerRadius: 2.5).fill(Palette.color(for: model)).frame(width: 10, height: 10)
                } else {
                    Image(systemName: "circle.dashed").font(.system(size: 10))
                        .foregroundStyle(Palette.textSecondary)
                }
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if isCurrent {
                    Label("当前", systemImage: "checkmark.circle.fill").font(.system(size: 11, weight: .semibold))
                        .fixedSize()
                }
            }
            .foregroundStyle(Palette.textPrimary)
            Text(detail).font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
                .lineLimit(2, reservesSpace: true)
            Text(priceText).font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.85)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isCurrent ? Palette.fill : Palette.card, in: shape)
        .overlay(shape.strokeBorder(isCurrent ? Palette.textPrimary : Palette.border, lineWidth: isCurrent ? 1.5 : 1))
        .contentShape(shape)
        .help("\(title)：\(detail)")
        .accessibilityElement(children: .combine)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 9, style: .continuous) }

    private var priceText: String {
        guard let model else { return "价格随实际使用的模型而定" }
        return PriceText.long(model.price, money: money)
    }
}
