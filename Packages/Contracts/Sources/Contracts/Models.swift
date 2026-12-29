import Foundation

/// 模型系列。
public enum ModelFamily: String, CaseIterable, Codable, Sendable {
    case fable, opus, sonnet, haiku
    case astra, sol, luna
    case carbon, neon, hydrogen, helium
    /// 各家认不出系列的模型，也用来代表整家。
    case claude, gpt, gemini, deepseek, local
    case other

    /// 显示名。
    public var title: String {
        switch self {
        case .fable: "Fable"
        case .opus: "Opus"
        case .sonnet: "Sonnet"
        case .haiku: "Haiku"
        case .astra: "Astra"
        case .sol: "Sol"
        case .luna: "Luna"
        case .carbon: "Carbon"
        case .neon: "Neon"
        case .hydrogen: "Hydrogen"
        case .helium: "Helium"
        case .claude, .gpt, .gemini, .deepseek, .local: vendor.title
        case .other: "其他"
        }
    }

    /// 所属的一家。
    public var vendor: AIVendor {
        switch self {
        case .fable, .opus, .sonnet, .haiku, .claude, .other: .claude
        case .astra, .sol, .luna, .gpt: .gpt
        case .carbon, .neon, .hydrogen, .helium, .gemini: .gemini
        case .deepseek: .deepseek
        case .local: .local
        }
    }

    /// 代表整家的系列。
    public static func whole(_ vendor: AIVendor) -> ModelFamily {
        switch vendor {
        case .claude: .claude
        case .gpt: .gpt
        case .gemini: .gemini
        case .deepseek: .deepseek
        case .local: .local
        }
    }

    /// 图表堆叠与列表中的固定顺序。
    public var order: Int { vendor.order * Self.allCases.count + (Self.allCases.firstIndex(of: self) ?? 0) }

    /// 是否是具体的系列，而不是代表整家的。
    public var isSpecific: Bool { self != .other && self != Self.whole(vendor) }
}

/// 模型编号的解析规则，所有模块共用。
public enum ModelID {
    /// Claude Code 写入本地提示时使用的占位模型名，不是真实请求。
    public static let synthetic = "<synthetic>"
    /// Antigravity 里的其他家模型：用的是 Antigravity 的额度，不能算进 Claude 或 GPT。
    private static let thirdPartyPrefix = "antigravity:"
    /// 在本机运行的模型。
    private static let localPrefix = "ollama:"
    private static let vendorPrefixes: [(prefix: String, vendor: AIVendor)] = [
        (thirdPartyPrefix, .gemini), (localPrefix, .local), ("gemini", .gemini), ("gpt", .gpt), ("codex", .gpt),
        ("deepseek", .deepseek),
    ]
    /// Antigravity 把思考强度写进了模型名，价格相同，合并统计。
    private static let effortSuffix = #"(-tiered)?-(minimal|low|medium|high|xhigh|max)$"#

    /// 规范化：去掉云平台前缀、日期后缀、`[1m]` 等修饰，得到例如 `claude-opus-5-6`。
    public static func canonical(_ raw: String) -> String {
        var id = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if let range = id.range(of: "anthropic.") { id = String(id[range.upperBound...]) }
        if let slash = id.lastIndex(of: "/") { id = String(id[id.index(after: slash)...]) }
        for pattern in [#"\[[^\]]*\]$"#, #"@.*$"#, #"-v\d+(:\d+)?$"#, #"-\d{8}$"#, #"-latest$"#] {
            id = id.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return id
    }

    /// Antigravity 记录里的模型编号；不是 Gemini 的模型加上前缀，表示用的是 Antigravity 的额度。
    public static func antigravity(_ raw: String) -> String {
        let id = canonical(raw).replacingOccurrences(of: effortSuffix, with: "", options: .regularExpression)
        return id.hasPrefix("gemini") ? id : thirdPartyPrefix + id
    }

    /// 本机模型的编号。
    public static func local(_ name: String) -> String { localPrefix + name.lowercased() }

    /// 用的是哪一家的额度。
    public static func vendor(_ id: String) -> AIVendor {
        let lowered = id.lowercased()
        return vendorPrefixes.first { lowered.hasPrefix($0.prefix) }?.vendor ?? .claude
    }

    /// 是否是 Antigravity 里的其他家模型。
    public static func isThirdParty(_ id: String) -> Bool { id.hasPrefix(thirdPartyPrefix) }

    /// 去掉来源前缀，得到官方的模型编号，用来查价格。
    public static func official(_ id: String) -> String {
        [thirdPartyPrefix, localPrefix].first(where: id.hasPrefix).map { String(id.dropFirst($0.count)) } ?? id
    }

    /// 解析系列。
    public static func family(_ id: String) -> ModelFamily {
        let vendor = vendor(id)
        let whole = ModelFamily.whole(vendor)
        guard !isThirdParty(id) else { return whole }
        let lowered = id.lowercased()
        let specific = ModelFamily.allCases.first {
            $0.isSpecific && $0.vendor == vendor && lowered.contains($0.rawValue)
        }
        return specific ?? (vendor == .claude ? .other : whole)
    }

    /// 解析版本号的各段，例如 `claude-opus-5-6` 得到 `[5, 6]`，`gpt-6.3-astra` 得到 `[6, 3]`。
    public static func version(_ id: String) -> [Int] {
        canonical(id).split(whereSeparator: { "-.".contains($0) }).compactMap { Int($0) }
    }

    /// 显示名，例如 `Opus 5.6`、`GPT-6.3 Astra`、`Gemini 4 Neon`；无法识别时返回原编号。
    public static func displayName(_ id: String) -> String {
        if isThirdParty(id) { return "\(displayName(official(id)))（Antigravity）" }
        let family = family(id)
        guard family.isSpecific else { return official(id) }
        let version = version(id).map(String.init).joined(separator: ".")
        switch family.vendor {
        case .gpt: return version.isEmpty ? "GPT \(family.title)" : "GPT-\(version) \(family.title)"
        case .gemini: return ["Gemini", version, family.title].filter { !$0.isEmpty }.joined(separator: " ")
        default: return version.isEmpty ? family.title : "\(family.title) \(version)"
        }
    }
}

/// 每百万 token 的价格（美元）。
public struct PriceRates: Hashable, Codable, Sendable {
    /// 输入。
    public var input: Double
    /// 输出。
    public var output: Double
    /// 5 分钟缓存写入。
    public var cacheWrite5m: Double
    /// 1 小时缓存写入。
    public var cacheWrite1h: Double
    /// 缓存读取。
    public var cacheRead: Double

    /// 逐项创建。
    public init(input: Double, output: Double, cacheWrite5m: Double, cacheWrite1h: Double, cacheRead: Double) {
        self.input = input
        self.output = output
        self.cacheWrite5m = cacheWrite5m
        self.cacheWrite1h = cacheWrite1h
        self.cacheRead = cacheRead
    }

    /// 用了缓存比不用缓存省下的费用（美元）：缓存读取便宜的部分，减去缓存写入贵出的部分。
    public func cacheSavings(_ tokens: TokenCounts) -> Double {
        let saved =
            Double(tokens.cacheRead) * (input - cacheRead) - Double(tokens.cacheWrite5m) * (cacheWrite5m - input)
            - Double(tokens.cacheWrite1h) * (cacheWrite1h - input)
        return saved / 1_000_000
    }

    /// 计算费用（美元）。
    public func cost(_ tokens: TokenCounts) -> Double {
        let perMillion =
            Double(tokens.input) * input + Double(tokens.output) * output + Double(tokens.cacheRead) * cacheRead
            + Double(tokens.cacheWrite5m) * cacheWrite5m + Double(tokens.cacheWrite1h) * cacheWrite1h
        return perMillion / 1_000_000
    }
}

/// 一个模型的完整价格。
public struct ModelPrice: Hashable, Codable, Sendable {
    /// 标准价格。
    public var base: PriceRates
    /// 加价档的价格：快速模式，或 DeepSeek 的高峰时段；没有则为 nil。
    public var fast: PriceRates?
    /// 长提示词价格；没有则为 nil。
    public var longPrompt: PriceRates?
    /// 提示词超过该长度时使用 `longPrompt`。
    public var longPromptThreshold: Int?

    /// 逐项创建。
    public init(
        base: PriceRates, fast: PriceRates? = nil, longPrompt: PriceRates? = nil, longPromptThreshold: Int? = nil
    ) {
        self.base = base
        self.fast = fast
        self.longPrompt = longPrompt
        self.longPromptThreshold = longPromptThreshold
    }

    /// 计算单次请求的费用（美元）。长提示词按每次请求单独判断，所以不能对合计 token 调用。
    public func cost(ofRequest tokens: TokenCounts, isFast: Bool) -> Double {
        rates(ofRequest: tokens, isFast: isFast).cost(tokens)
    }

    /// 单次请求因为用了缓存省下的费用（美元），同样不能对合计 token 调用。
    public func cacheSavings(ofRequest tokens: TokenCounts, isFast: Bool) -> Double {
        rates(ofRequest: tokens, isFast: isFast).cacheSavings(tokens)
    }

    /// 单次请求适用的一档价格。
    private func rates(ofRequest tokens: TokenCounts, isFast: Bool) -> PriceRates {
        if isFast, let fast { return fast }
        if let longPrompt, let longPromptThreshold, tokens.prompt > longPromptThreshold { return longPrompt }
        return base
    }
}

/// 查询价格。
public protocol PriceBook: Sendable {
    /// 返回模型价格；未知模型返回 nil。参数是规范化后的模型编号。
    func price(for modelID: String) -> ModelPrice?
}

/// 界面展示用的模型信息。
public struct ModelInfo: Hashable, Sendable, Identifiable {
    /// 规范化后的模型编号。
    public var id: String
    /// 显示名。
    public var displayName: String
    /// 系列。
    public var family: ModelFamily
    /// 在系列中的新旧：0 是最新一代，1 是上一代，2 及以上更旧。决定图表颜色深浅。
    public var generation: Int
    /// 价格；未知为 nil。
    public var price: ModelPrice?

    /// 逐项创建。
    public init(id: String, displayName: String, family: ModelFamily, generation: Int, price: ModelPrice?) {
        self.id = id
        self.displayName = displayName
        self.family = family
        self.generation = generation
        self.price = price
    }

    /// 代表整家的条目，用在按家汇总的图表和图例里。
    public static func whole(_ vendor: AIVendor) -> ModelInfo {
        ModelInfo(
            id: "vendor:\(vendor.rawValue)", displayName: vendor.title, family: .whole(vendor), generation: 0,
            price: nil)
    }
}

/// 模型目录：名称、新旧和价格。
public protocol ModelCatalog: PriceBook {
    /// 全部已知模型，按系列顺序、由新到旧排列。
    var models: [ModelInfo] { get }
    /// 查询模型；目录里没有的模型也返回可显示的信息（价格为 nil）。
    func info(for modelID: String) -> ModelInfo
}

/// Claude Code 当前的默认模型设置。
public struct DefaultModelState: Hashable, Sendable {
    /// 设置文件里的原值，例如 `sonnet`；nil 表示没有设置，跟随官方默认。
    public var value: String?
    /// 该设置对应的具体模型；无法判断时为 nil。
    public var resolvedModelID: String?

    /// 逐项创建。
    public init(value: String?, resolvedModelID: String?) {
        self.value = value
        self.resolvedModelID = resolvedModelID
    }
}

/// 可选的默认模型。
public struct DefaultModelOption: Hashable, Sendable, Identifiable {
    /// 写入设置文件的值；nil 表示删除该设置、跟随官方默认。
    public var value: String?
    /// 显示名。
    public var title: String
    /// 一句话说明。
    public var detail: String
    /// 对应的具体模型；用于显示颜色和价格。
    public var modelID: String?
    /// 标识。
    public var id: String { value ?? "__default__" }

    /// 逐项创建。
    public init(value: String?, title: String, detail: String, modelID: String?) {
        self.value = value
        self.title = title
        self.detail = detail
        self.modelID = modelID
    }
}

/// 读写 Claude Code 的默认模型设置。
public protocol DefaultModelStore: Sendable {
    /// 可选项。
    var options: [DefaultModelOption] { get }
    /// 读取当前设置。
    func current() throws -> DefaultModelState
    /// 修改默认模型；nil 表示删除该设置。必须保留文件里的其他内容。
    func setDefault(_ value: String?) throws
}
