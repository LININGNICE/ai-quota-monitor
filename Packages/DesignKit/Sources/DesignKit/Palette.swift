import AppKit
import Contracts
import SwiftUI

/// 全部颜色。浅色与深色分别取值；模型配色已用色觉缺陷校验脚本验证，不要自行增改。
public enum Palette {
    /// 页面底色。
    public static let page = dynamic(0xF6F6F4, 0x141415)
    /// 卡片底色，也是图表底色。
    public static let card = dynamic(0xFFFFFF, 0x1C1C1E)
    /// 卡片描边。
    public static let border = dynamic(0x0B0B0B, 0xFFFFFF, alpha: 0.10)
    /// 悬停与次级填充。
    public static let fill = dynamic(0x0B0B0B, 0xFFFFFF, alpha: 0.055)
    /// 主要文字。
    public static let textPrimary = dynamic(0x191919, 0xEFEFEF)
    /// 次要文字、坐标轴文字、图例。
    public static let textSecondary = dynamic(0x666666, 0x9C9C9C)
    /// 网格线。
    public static let grid = dynamic(0xE7E7E7, 0x303030)
    /// 坐标轴基线。
    public static let axis = dynamic(0xC2C2C2, 0x474747)
    /// 热力图等单一色阶的最深色。
    public static let sequential = dynamic(0x1757AC, 0x6AABF1)

    /// 额度条填充色。
    public static func fill(for level: QuotaLevel) -> Color {
        switch level {
        case .comfortable: dynamic(0x0AAC23, 0x0AAC23)
        case .tight: dynamic(0xFBB315, 0xFBB315)
        case .critical, .exhausted: dynamic(0xDC3C3D, 0xDC3C3D)
        }
    }

    /// 额度折线颜色；浅色模式下加深，保证细线看得清。
    public static func line(for level: QuotaLevel) -> Color {
        switch level {
        case .comfortable: dynamic(0x008A17, 0x0AAC23)
        case .tight: dynamic(0xB87700, 0xFBB315)
        case .critical, .exhausted: dynamic(0xDC3C3D, 0xEB6263)
        }
    }

    /// 模型颜色：系列决定色相，新旧决定深浅。两代以前的旧模型和认不出系列的模型统一用灰色。
    public static func color(for model: ModelInfo) -> Color {
        guard let pair = modelColors[model.family], pair.indices.contains(model.generation) else {
            return dynamic(0x9A9A98, 0x7C7C7A)
        }
        return pair[model.generation]
    }

    private static let modelColors: [ModelFamily: [Color]] = [
        .fable: [dynamic(0xF47230, 0xE76624), dynamic(0xD1477F, 0xDC4A96)],
        .opus: [dynamic(0x6A4CE2, 0x9887EF), dynamic(0xA898F0, 0x6650C8)],
        .sonnet: [dynamic(0x1B64BE, 0x519CED), dynamic(0x6AABF1, 0x1F66BD)],
        .haiku: [dynamic(0x00B894, 0x00A888), dynamic(0xF2A600, 0xD28E05)],
        .astra: [dynamic(0x0B8F6A, 0x12A77E), dynamic(0x5BC2A3, 0x007353)],
        .sol: [dynamic(0x1B64BE, 0x519CED), dynamic(0x6AABF1, 0x1F66BD)],
        .luna: [dynamic(0xC9820A, 0xD28E05)],
        .carbon: [dynamic(0x1B64BE, 0x519CED)],
        .neon: [dynamic(0xF2A600, 0xD28E05)],
        .hydrogen: [dynamic(0x6A4CE2, 0x9887EF)],
        .helium: [dynamic(0xF47230, 0xE76624)],
        .claude: [color(for: AIVendor.claude)],
        .gpt: [color(for: AIVendor.gpt)],
        .gemini: [color(for: AIVendor.gemini)],
        .deepseek: [color(for: AIVendor.deepseek)],
        .local: [color(for: AIVendor.local)],
    ]

    /// 代表整家的颜色，用在按家汇总的图表里；同一张图里不和单个模型的颜色混用。
    public static func color(for vendor: AIVendor) -> Color {
        switch vendor {
        case .claude: dynamic(0xF47230, 0xE76624)
        case .gpt: dynamic(0x00A078, 0x00A888)
        case .gemini: dynamic(0x1B64BE, 0x519CED)
        case .deepseek: dynamic(0xF2A600, 0xD28E05)
        case .local: dynamic(0xD1477F, 0xDC4A96)
        }
    }

    private static func dynamic(_ light: Int, _ dark: Int, alpha: Double = 1) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return NSColor(hex: isDark ? dark : light, alpha: alpha)
            })
    }
}

extension NSColor {
    fileprivate convenience init(hex: Int, alpha: Double) {
        let channel = { (shift: Int) in CGFloat((hex >> shift) & 0xFF) / 255 }
        self.init(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: alpha)
    }
}

/// 间距与圆角。
public enum Metrics {
    /// 页面边距。
    public static let page: CGFloat = 24
    /// 卡片之间的间距。
    public static let gap: CGFloat = 16
    /// 卡片内边距。
    public static let card: CGFloat = 18
    /// 卡片圆角。
    public static let radius: CGFloat = 12
    /// 内容最大宽度。
    public static let maxWidth: CGFloat = 1_180
    /// 柱子最大宽度。
    public static let maxBarWidth: CGFloat = 24
}

extension QuotaLevel {
    /// 中文名称。
    public var title: String {
        switch self {
        case .comfortable: "充足"
        case .tight: "偏紧"
        case .critical: "告急"
        case .exhausted: "已用完"
        }
    }

    /// 配套图标；状态不能只靠颜色表达。
    public var symbol: String {
        switch self {
        case .comfortable: "checkmark.circle.fill"
        case .tight: "exclamationmark.circle.fill"
        case .critical: "exclamationmark.triangle.fill"
        case .exhausted: "xmark.octagon.fill"
        }
    }
}
