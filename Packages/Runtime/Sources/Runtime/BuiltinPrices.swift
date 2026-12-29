import Contracts

/// 内置官方价格（美元/百万 token，2026-12）。
enum BuiltinPrices {
    /// 按规范化编号索引的价格表。
    static let table = claude.merging(others) { first, _ in first }

    private static let claude: [String: ModelPrice] = [
        "claude-fable-5-2": ModelPrice(base: rates(8, 10, 16, 0.20, 40), fast: rates(16, 20, 32, 0.40, 80)),
        "claude-fable-5-1": ModelPrice(base: rates(10, 12.5, 20, 0.25, 50)),
        "claude-fable-5": ModelPrice(base: rates(10, 12.5, 20, 1, 50)),
        "claude-opus-5-6": ModelPrice(base: rates(4, 5, 8, 0.20, 20), fast: rates(8, 10, 16, 0.40, 40)),
        "claude-opus-5-5": ModelPrice(base: rates(4, 5, 8, 0.20, 20), fast: rates(8, 10, 16, 0.40, 40)),
        "claude-opus-5": ModelPrice(base: rates(5, 6.25, 10, 0.50, 25), fast: rates(10, 12.5, 20, 1, 50)),
        "claude-opus-4-8": opus4,
        "claude-opus-4-7": opus4,
        "claude-opus-4-6": opus4,
        "claude-opus-4-5": opus4,
        "claude-sonnet-5-6": ModelPrice(base: rates(2, 2.5, 4, 0.10, 10)),
        "claude-sonnet-5-5": ModelPrice(base: rates(2, 2.5, 4, 0.10, 10)),
        "claude-sonnet-5": ModelPrice(base: rates(2, 2.5, 4, 0.20, 10)),
        "claude-sonnet-4-6": sonnet4,
        "claude-sonnet-4-5": sonnet4,
        "claude-haiku-5-5": ModelPrice(
            base: rates(0.10, 0.125, 0.20, 0.01, 0.50), longPrompt: rates(0.50, 0.625, 1, 0.05, 2.50),
            longPromptThreshold: 100_000),
        "claude-haiku-4-5": ModelPrice(base: rates(1, 1.25, 2, 0.10, 5)),
    ]

    /// GPT 的两种缓存写入价分别对应 30 分钟和 12 小时；Gemini 和 DeepSeek 的缓存写入按输入价计。
    /// GPT 的「快速」是优先处理；DeepSeek 的「快速」是高峰时段。
    private static let others: [String: ModelPrice] = [
        "gpt-6.3-astra": astra,
        "gpt-6.2-astra": astra,
        "gpt-6.2-sol": sol,
        "gpt-6.1-sol": sol,
        "gpt-6-luna": ModelPrice(
            base: rates(0.10, 0.125, 0.25, 0.01, 0.50), fast: rates(0.20, 0.25, 0.50, 0.02, 1),
            longPrompt: rates(0.20, 0.25, 0.50, 0.02, 0.75), longPromptThreshold: gptLongPrompt),
        "gemini-4-carbon": ModelPrice(base: rates(4, 4, 4, 0.20, 20)),
        "gemini-4-neon": ModelPrice(base: rates(3, 3, 3, 0.15, 15)),
        "gemini-4-hydrogen": ModelPrice(base: rates(1.50, 1.50, 1.50, 0.075, 7.50)),
        "gemini-helium": ModelPrice(base: rates(1.50, 1.50, 1.50, 0.075, 7.50)),
        "deepseek-flash": ModelPrice(
            base: rates(0.15, 0.15, 0.15, 0.003, 0.60), fast: rates(0.30, 0.30, 0.30, 0.006, 1.20)),
    ]

    /// 本机运行的模型不花钱。
    static let free = ModelPrice(base: rates(0, 0, 0, 0, 0))

    private static let gptLongPrompt = 272_000
    private static let astra = ModelPrice(
        base: rates(8, 10, 20, 0.40, 40), fast: rates(16, 20, 40, 0.80, 80), longPrompt: rates(16, 20, 40, 0.80, 60),
        longPromptThreshold: gptLongPrompt)
    private static let sol = ModelPrice(
        base: rates(2, 2.5, 5, 0.10, 10), fast: rates(4, 5, 10, 0.20, 20), longPrompt: rates(4, 5, 10, 0.20, 15),
        longPromptThreshold: gptLongPrompt)
    private static let opus4 = ModelPrice(base: rates(5, 6.25, 10, 0.50, 25))
    private static let sonnet4 = ModelPrice(base: rates(3, 3.75, 6, 0.30, 15))

    /// 参数顺序：输入、5 分钟缓存写、1 小时缓存写、缓存读、输出。
    private static func rates(
        _ input: Double, _ write5m: Double, _ write1h: Double, _ read: Double, _ output: Double
    ) -> PriceRates {
        PriceRates(input: input, output: output, cacheWrite5m: write5m, cacheWrite1h: write1h, cacheRead: read)
    }
}
