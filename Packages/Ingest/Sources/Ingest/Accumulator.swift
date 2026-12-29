import Contracts
import Foundation
import SQLiteKit

/// 累加分组查询结果。
struct Accumulator {
    /// 与 ``read(_:from:)`` 对应的聚合列。
    static let columns = """
        SUM(input), SUM(output), SUM(cache_read), SUM(write_5m), SUM(write_1h), TOTAL(cost), COUNT(*),
        COUNT(*) - COUNT(cost), MAX(ts), TOTAL(saved)
        """

    private(set) var totals = UsageTotals()
    private(set) var latest: Int64 = .min
    private(set) var costByModel: [String: Double] = [:]
    private var sessions: Set<String> = []

    /// 从第 `column` 列开始读取一行聚合结果。
    static func read(_ row: Statement, from column: Int32) -> (totals: UsageTotals, latest: Int64) {
        let tokens = TokenCounts(
            input: row.int(column), output: row.int(column + 1), cacheRead: row.int(column + 2),
            cacheWrite5m: row.int(column + 3), cacheWrite1h: row.int(column + 4))
        let totals = UsageTotals(
            tokens: tokens, costUSD: row.double(column + 5), requests: row.int(column + 6),
            unpricedRequests: row.int(column + 7), cacheSavingsUSD: row.double(column + 9))
        return (totals, Int64(row.int(column + 8)))
    }

    mutating func add(_ group: AggregateRow) {
        totals.tokens += group.totals.tokens
        totals.costUSD += group.totals.costUSD
        totals.requests += group.totals.requests
        totals.unpricedRequests += group.totals.unpricedRequests
        totals.cacheSavingsUSD += group.totals.cacheSavingsUSD
        latest = max(latest, group.latest)
        costByModel[group.model, default: 0] += group.totals.costUSD
        sessions.insert(group.session)
        totals.sessions = sessions.count
    }
}

/// 一组（某来源、某模型）的聚合结果。
struct AggregateRow {
    var actor: Int
    var session: String
    var model: String
    var totals: UsageTotals
    var latest: Int64
}
