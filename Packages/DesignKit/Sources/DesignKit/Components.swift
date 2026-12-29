import Contracts
import SwiftUI

/// 页面外框：标题、右侧工具区、可滚动内容。
public struct PageScaffold<Toolbar: View, Content: View>: View {
    private let title: String
    private let subtitle: String?
    private let toolbar: Toolbar
    private let content: Content

    /// 创建页面。
    public init(
        title: String, subtitle: String? = nil, @ViewBuilder toolbar: () -> Toolbar,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.toolbar = toolbar()
        self.content = content()
    }

    /// 视图内容。
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.gap) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                        if let subtitle {
                            Text(subtitle).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                        }
                    }
                    Spacer(minLength: 16)
                    toolbar
                }
                content
            }
            .padding(Metrics.page)
            .frame(maxWidth: Metrics.maxWidth)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.page)
    }
}

/// 卡片。
public struct Card<Content: View>: View {
    private let content: Content

    /// 创建卡片。
    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    /// 视图内容。
    public var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(Metrics.card)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .strokeBorder(Palette.border, lineWidth: 1))
    }
}

/// 卡片标题行。
public struct CardHeader<Trailing: View>: View {
    private let title: String
    private let subtitle: String?
    private let trailing: Trailing

    /// 创建标题行；右侧可放筛选控件或按钮。
    public init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    /// 视图内容。
    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                if let subtitle {
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    /// 创建没有右侧内容的标题行。
    public init(_ title: String, subtitle: String? = nil) { self.init(title, subtitle: subtitle) { EmptyView() } }
}

/// 单个指标：名称、数值和一行说明。
public struct StatTile: View {
    private let label: String
    private let value: String
    private let note: String?

    /// 创建指标。
    public init(_ label: String, value: String, note: String? = nil) {
        self.label = label
        self.value = value
        self.note = note
    }

    /// 视图内容。
    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
            Text(value).font(.system(size: 24, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.7)
            if let note { Text(note).font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// 额度条。竖线标出匀速使用时此刻应到的位置。
public struct Meter: View {
    /// 匀速标记超出额度条上下边的高度。
    private static let markerOverhang: CGFloat = 3

    private let percent: Double
    private let level: QuotaLevel
    private let pace: Double?
    private let height: CGFloat

    /// 创建额度条；百分比取 0...100。
    public init(percent: Double, level: QuotaLevel, pace: Double? = nil, height: CGFloat = 8) {
        self.percent = percent
        self.level = level
        self.pace = pace
        self.height = height
    }

    /// 视图内容。
    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let fraction = min(1, max(0, percent / 100))
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.fill(for: level).opacity(0.18)).frame(height: height)
                Capsule().fill(Palette.fill(for: level))
                    .frame(width: fraction == 0 ? 0 : max(height, width * fraction), height: height)
                if let pace {
                    RoundedRectangle(cornerRadius: 1).fill(Palette.textPrimary.opacity(0.55))
                        .frame(width: 2, height: height + Self.markerOverhang * 2)
                        .offset(x: min(width - 2, max(0, width * pace / 100 - 1)))
                }
            }
            .frame(height: proxy.size.height)
        }
        .frame(height: height + Self.markerOverhang * 2)
        .accessibilityElement()
        .accessibilityLabel("已用 \(Fmt.percent(percent))，\(level.title)")
    }
}

/// 松紧程度标签：图标加文字。
public struct LevelBadge: View {
    private let level: QuotaLevel

    /// 创建标签。
    public init(_ level: QuotaLevel) { self.level = level }

    /// 视图内容。
    public var body: some View {
        Label {
            Text(level.title).foregroundStyle(Palette.textPrimary)
        } icon: {
            Image(systemName: level.symbol).foregroundStyle(Palette.line(for: level))
        }
        .font(.system(size: 11.5, weight: .medium))
        .labelStyle(.titleAndIcon)
    }
}

/// 模型名称，前面带颜色标记。
public struct ModelLabel: View {
    private let model: ModelInfo
    private let size: CGFloat

    /// 创建模型名称。
    public init(_ model: ModelInfo, size: CGFloat = 12) {
        self.model = model
        self.size = size
    }

    /// 视图内容。
    public var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2.5).fill(Palette.color(for: model)).frame(width: size - 3, height: size - 3)
            Text(model.displayName).font(.system(size: size)).foregroundStyle(Palette.textPrimary).lineLimit(1)
        }
    }
}

/// 自动换行的横向排列，用于图例和筛选标签。
public struct FlowLayout: Layout {
    private let spacing: CGFloat

    /// 创建布局。
    public init(spacing: CGFloat = 12) { self.spacing = spacing }

    /// 计算尺寸。
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(
            width: proposal.width.map { min($0, result.size.width) } ?? result.size.width, height: result.size.height)
    }

    /// 放置子视图。
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, origin) in zip(subviews, arrange(width: bounds.width, subviews: subviews).origins) {
            subview.place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var (origins, x, y, rowHeight, maxX): ([CGPoint], CGFloat, CGFloat, CGFloat, CGFloat) = ([], 0, 0, 0, 0)
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                (x, y) = (0, y + rowHeight + spacing * 0.6)
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            maxX = max(maxX, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: maxX, height: y + rowHeight), origins)
    }
}

/// 图例。
public struct ModelLegend: View {
    private let models: [ModelInfo]

    /// 创建图例。
    public init(_ models: [ModelInfo]) { self.models = models }

    /// 视图内容。
    public var body: some View {
        FlowLayout(spacing: 14) { ForEach(models) { ModelLabel($0, size: 11.5) } }
    }
}

/// 图表悬停提示的外框。
public struct TooltipBox<Content: View>: View {
    private let content: Content

    /// 创建提示。
    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    /// 视图内容。
    public var body: some View {
        VStack(alignment: .leading, spacing: 5) { content }
            .font(.system(size: 11.5))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.border, lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
    }
}

/// 没有数据或出错时的占位：说明情况，并给出下一步。
public struct EmptyState: View {
    private let symbol: String
    private let title: String
    private let message: String
    private let action: (title: String, run: () -> Void)?

    /// 创建占位。
    public init(symbol: String, title: String, message: String, action: (title: String, run: () -> Void)? = nil) {
        self.symbol = symbol
        self.title = title
        self.message = message
        self.action = action
    }

    /// 视图内容。
    public var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 26, weight: .light)).foregroundStyle(Palette.textSecondary)
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.textPrimary)
            Text(message).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center).frame(maxWidth: 380)
            if let action { Button(action.title, action: action.run).controlSize(.regular).padding(.top, 4) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 28)
    }
}
