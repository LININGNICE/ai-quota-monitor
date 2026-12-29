import Foundation

/// 用量和额度归属的一家。
public enum AIVendor: String, CaseIterable, Codable, Sendable, Identifiable {
    case claude, gpt, gemini, deepseek, local

    /// 有额度可以监测的几家，按界面上的固定顺序。
    public static let withQuota: [AIVendor] = [.claude, .gpt, .gemini]

    /// 标识。
    public var id: String { rawValue }
    /// 显示名。
    public var title: String {
        switch self {
        case .claude: "Claude"
        case .gpt: "GPT"
        case .gemini: "Gemini"
        case .deepseek: "DeepSeek"
        case .local: "本机模型"
        }
    }

    /// 提供额度读数的本机程序。
    public var toolName: String {
        switch self {
        case .claude: "Claude Code"
        case .gpt: "Codex"
        case .gemini: "Antigravity"
        case .deepseek: "DeepSeek"
        case .local: "Ollama"
        }
    }

    /// 图表与列表中的固定顺序。
    public var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// 付费套餐没了时的文案，菜单栏和总览页共用。
public enum LapsedPlanText {
    /// 结论。只凭额度判断，没有看过订阅页面，所以说「可能」。
    public static let title = "付费套餐可能已到期"
    /// 依据和该怎么办。
    public static let advice = "账号现在只有免费档的每周额度，先别用。续费后这里会自动恢复。"
}

/// 一家的额度读数和读取情况。
public struct VendorQuota: Hashable, Sendable {
    /// 最近一次读数；还没读到过时为 nil。
    public var snapshot: QuotaSnapshot?
    /// 读取阶段。
    public var phase: LoadPhase

    /// 逐项创建。
    public init(snapshot: QuotaSnapshot? = nil, phase: LoadPhase = .idle) {
        self.snapshot = snapshot
        self.phase = phase
    }
}
