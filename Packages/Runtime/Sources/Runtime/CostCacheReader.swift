import Contracts
import Foundation

/// 读取 `~/.claude.json` 里缓存的官方价格。只取价格这一个键，不保留其他内容。
enum CostCacheReader {
    private static let cacheKey = "additionalModelCostsCache"

    /// 用缓存价格覆盖或补充价格表；任何格式问题都静默忽略。
    static func merge(file: URL, into prices: inout [String: ModelPrice]) {
        guard let cache = JSONFile.object(at: file)?[cacheKey] as? [String: Any] else {
            return
        }
        // 规范编号的键最后处理，使它优先于带日期后缀的键。
        let keys = cache.keys.sorted { lhs, rhs in
            let left = ModelID.canonical(lhs) == lhs
            let right = ModelID.canonical(rhs) == rhs
            return left == right ? lhs < rhs : right
        }
        for key in keys {
            let id = ModelID.canonical(key)
            if let entry = cache[key] as? [String: Any], let price = price(entry, fallback: prices[id]) {
                prices[id] = price
            }
        }
    }

    private static func price(_ entry: [String: Any], fallback: ModelPrice?) -> ModelPrice? {
        guard let base = rates(entry) else {
            return nil
        }
        var result = ModelPrice(
            base: base, fast: fallback?.fast, longPrompt: fallback?.longPrompt,
            longPromptThreshold: fallback?.longPromptThreshold)
        if let fast = (entry["fast"] as? [String: Any]).flatMap(rates) {
            result.fast = fast
        }
        if let long = entry["longPrompt"] as? [String: Any], let longRates = rates(long),
            let threshold = number(long["abovePromptTokens"]).flatMap({ Int(exactly: $0) })
        {
            result.longPrompt = longRates
            result.longPromptThreshold = threshold
        }
        return result
    }

    private static func rates(_ entry: [String: Any]) -> PriceRates? {
        guard let input = number(entry["inputTokens"]), let output = number(entry["outputTokens"]),
            let write5m = number(entry["promptCacheWriteTokens"]),
            let write1h = number(entry["promptCacheWrite1hTokens"]),
            let read = number(entry["promptCacheReadTokens"])
        else {
            return nil
        }
        return PriceRates(
            input: input, output: output, cacheWrite5m: write5m, cacheWrite1h: write1h, cacheRead: read)
    }

    /// 非负有限数；布尔值不算数字。
    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
            return nil
        }
        let result = number.doubleValue
        return result.isFinite && result >= 0 ? result : nil
    }
}
