import Contracts
import Foundation
import SQLiteKit

/// 费用计算与价格签名。
enum CostBook {
    private static let signatureKey = "price_signature"

    /// 单次请求的费用和缓存省下的费用；未知价格都是空值。
    static func amounts(model: String, tokens: TokenCounts, isFast: Bool, prices: any PriceBook) -> [SQLiteValue] {
        let price = prices.price(for: model)
        return [
            .optional(price?.cost(ofRequest: tokens, isFast: isFast)),
            .optional(price?.cacheSavings(ofRequest: tokens, isFast: isFast)),
        ]
    }

    /// 库里出现过的模型所用价格的签名。
    static func signature(_ database: Database, prices: any PriceBook) throws -> String {
        let models = try database.query("SELECT DISTINCT model FROM events") { $0.text(0) ?? "" }
        var used: [String: ModelPrice] = [:]
        for model in models { used[model] = prices.price(for: model) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(used), as: UTF8.self)
    }

    static func saveSignature(_ database: Database, prices: any PriceBook) throws {
        try database.run(
            "INSERT OR REPLACE INTO meta(key, value) VALUES(?, ?)",
            [.text(signatureKey), .text(try signature(database, prices: prices))])
    }

    /// 价格变化时重算全部费用。
    static func repriceIfNeeded(_ database: Database, prices: any PriceBook) throws {
        let stored = try database.query("SELECT value FROM meta WHERE key = ?", [.text(signatureKey)]) { $0.text(0) }
        guard stored.first != .some(try signature(database, prices: prices)) else { return }
        try database.transaction {
            let select = try database.statement(
                "SELECT rowid, model, input, output, cache_read, write_5m, write_1h, fast FROM events")
            while try select.step() {
                let tokens = TokenCounts(
                    input: select.int(2), output: select.int(3), cacheRead: select.int(4),
                    cacheWrite5m: select.int(5), cacheWrite1h: select.int(6))
                let amounts = amounts(
                    model: select.text(1) ?? "", tokens: tokens, isFast: select.int(7) != 0, prices: prices)
                try database.run(
                    "UPDATE events SET cost = ?, saved = ? WHERE rowid = ?", amounts + [.int(select.int(0))])
            }
            select.reset()
            try saveSignature(database, prices: prices)
        }
    }
}
