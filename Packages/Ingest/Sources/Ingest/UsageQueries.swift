import Contracts
import Foundation
import SQLiteKit

/// 记住最近几次分组合计。合计、各模型用量和三种排行都基于它，切换页面时可以少查几遍。
final class AggregateCache {
    /// 决定查询结果的条件。
    struct Key: Hashable {
        var interval: DateInterval
        var models: Set<String>?
    }

    private static let limit = 4

    private var entries: [(key: Key, rows: [AggregateRow])] = []

    func rows(for key: Key, load: () throws -> [AggregateRow]) rethrows -> [AggregateRow] {
        if let hit = entries.first(where: { $0.key == key }) { return hit.rows }
        let rows = try load()
        entries = Array(([(key, rows)] + entries).prefix(Self.limit))
        return rows
    }

    /// 写入新数据后必须清空。
    func clear() { entries = [] }
}

/// 协议里的全部查询。时间段一律左闭右开。
struct UsageQueries {
    /// SQL 中的时间片长度；所有时区偏移都是它的整数倍，所以可以安全地归入本地时间段。
    private static let slotMilliseconds = 300_000
    private static let slot = "ts / \(slotMilliseconds)"
    private static let daysPerWeek = 7
    /// 系统日历里周日为 1，减去该偏移后周一为 1。
    private static let weekdayShift = 5
    private static let resetTolerance: TimeInterval = 600

    let database: Database
    var calendar = Calendar.current
    var cache = AggregateCache()

    /// WHERE 子句与参数。
    static func filter(_ interval: DateInterval, _ models: Set<String>?) -> (sql: String, values: [SQLiteValue]) {
        var sql = "ts >= ? AND ts < ?"
        var values: [SQLiteValue] = [
            .integer(Timestamp.boundary(interval.start)), .integer(Timestamp.boundary(interval.end)),
        ]
        if let models {
            sql += " AND model IN (SELECT value FROM json_each(?))"
            let data = (try? JSONEncoder().encode(models.sorted())) ?? Data("[]".utf8)
            values.append(.text(String(decoding: data, as: UTF8.self)))
        }
        return (sql, values)
    }

    func earliest() throws -> Date? {
        try database.query("SELECT MIN(ts) FROM events") { row in
            row.isNull(0) ? nil : Timestamp.date(Int64(row.int(0)))
        }.first ?? nil
    }

    func points(in interval: DateInterval, bucket: TimeBucket, models: Set<String>?) throws -> [UsagePoint] {
        let filter = Self.filter(interval, models)
        let sql = """
            SELECT \(Self.slot), model, \(Accumulator.columns) FROM events WHERE \(filter.sql)
            GROUP BY 1, 2 ORDER BY 1, 2
            """
        var points: [String: UsagePoint] = [:]
        _ = try database.query(sql, filter.values) { row in
            let start = bucket.start(of: date(ofSlot: row.int(0)), calendar: calendar)
            let totals = Accumulator.read(row, from: 2).totals
            var point = UsagePoint(start: start, model: row.text(1) ?? "", tokens: .zero, costUSD: 0, requests: 0)
            point = points[point.id] ?? point
            point.tokens += totals.tokens
            point.costUSD += totals.costUSD
            point.requests += totals.requests
            points[point.id] = point
        }
        return points.values.sorted { ($0.start, $0.model) < ($1.start, $1.model) }
    }

    func totals(in interval: DateInterval, models: Set<String>?) throws -> UsageTotals {
        var sum = Accumulator()
        for row in try aggregates(in: interval, models: models) { sum.add(row) }
        return sum.totals
    }

    func modelUsage(in interval: DateInterval) throws -> [ModelUsage] {
        var groups: [String: Accumulator] = [:]
        for row in try aggregates(in: interval, models: nil) { groups[row.model, default: Accumulator()].add(row) }
        return
            groups.map { model, sum in
                ModelUsage(model: model, totals: sum.totals, lastUsed: Timestamp.date(sum.latest))
            }
            .sorted { ($1.totals.costUSD, $0.model) < ($0.totals.costUSD, $1.model) }
    }

    func breakdown(
        _ dimension: BreakdownDimension, in interval: DateInterval, models: Set<String>?, limit: Int
    ) throws -> [BreakdownRow] {
        let actors = try actors()
        var groups: [String: Accumulator] = [:]
        var newest: [String: (actor: UsageActor, latest: Int64)] = [:]
        for row in try aggregates(in: interval, models: models) {
            guard let actor = actors[row.actor] else { continue }
            let key =
                switch dimension {
                case .project: actor.project
                case .session: actor.session
                case .agentType: actor.typeID
                }
            groups[key, default: Accumulator()].add(row)
            if row.latest >= newest[key]?.latest ?? .min { newest[key] = (actor, row.latest) }
        }
        let ranked = groups.sorted { ($1.value.totals.costUSD, $0.key) < ($0.value.totals.costUSD, $1.key) }
        let titles = dimension == .session ? try titles() : [:]
        return ranked.prefix(max(0, limit)).compactMap { key, sum in
            guard let actor = newest[key]?.actor else { return nil }
            var row = BreakdownRow(
                id: key, title: actor.typeTitle, totals: sum.totals, costByModel: sum.costByModel,
                lastUsed: Timestamp.date(sum.latest))
            if dimension == .project {
                row.title = Labels.directoryName(key)
                row.subtitle = key
            } else if dimension == .session {
                row.title = Labels.session(id: key, title: titles[key])
                row.subtitle = Labels.directoryName(actor.project)
            }
            return row
        }
    }

    func heat(in interval: DateInterval, models: Set<String>?) throws -> [HeatCell] {
        let filter = Self.filter(interval, models)
        let sql = """
            SELECT \(Self.slot), a.session, \(Accumulator.columns)
            FROM events JOIN actors a ON a.id = events.actor WHERE \(filter.sql) GROUP BY 1, 2
            """
        var cells: [Int: Accumulator] = [:]
        _ = try database.query(sql, filter.values) { row in
            let time = date(ofSlot: row.int(0))
            let weekday = (calendar.component(.weekday, from: time) + Self.weekdayShift) % Self.daysPerWeek + 1
            let key = HeatCell(weekday: weekday, hour: calendar.component(.hour, from: time), totals: .init()).id
            let group = Accumulator.read(row, from: 2)
            cells[key, default: Accumulator()].add(
                AggregateRow(
                    actor: 0, session: row.text(1) ?? "", model: "", totals: group.totals, latest: group.latest))
        }
        return cells.sorted { $0.key < $1.key }.map { key, sum in
            HeatCell(weekday: key / 100, hour: key % 100, totals: sum.totals)
        }
    }

    func concurrency(in interval: DateInterval, bucket: TimeBucket) throws -> [ConcurrencyPoint] {
        struct Slot: Hashable {
            var start: Date
            var model: String
        }
        let filter = Self.filter(interval, nil)
        let sql = """
            SELECT DISTINCT \(Self.slot), model, a.session, a.agent
            FROM events JOIN actors a ON a.id = events.actor WHERE \(filter.sql)
            """
        var members: [Slot: Set<String>] = [:]
        _ = try database.query(sql, filter.values) { row in
            let start = bucket.start(of: date(ofSlot: row.int(0)), calendar: calendar)
            let identity = "\(row.text(2) ?? "")\u{0}\(row.text(3) ?? "")"
            members[Slot(start: start, model: row.text(1) ?? ""), default: []].insert(identity)
        }
        return members.map { ConcurrencyPoint(start: $0.key.start, model: $0.key.model, agents: $0.value.count) }
            .sorted { ($0.start, $0.model) < ($1.start, $1.model) }
    }

    /// 按时间升序的额度读数。
    ///
    /// 多个会话同时在用时，记录下来的读数会有先后颠倒，重置时间也有几十秒的抖动；同一周期内只保留往上涨的。
    func readings(windowID: String, in interval: DateInterval) throws -> [QuotaSample] {
        let sql = """
            SELECT ts, percent, resets_at FROM readings WHERE window_id = ? AND ts >= ? AND ts < ? ORDER BY ts
            """
        let range = Self.filter(interval, nil).values
        var samples: [QuotaSample] = []
        _ = try database.query(sql, [.text(windowID)] + range) { row in
            var sample = QuotaSample(
                windowID: windowID, at: Timestamp.date(Int64(row.int(0))), usedPercent: row.double(1),
                resetsAt: row.isNull(2) ? nil : Date(timeIntervalSince1970: row.double(2)), source: .official)
            if let last = samples.last, Self.isSameReset(last.resetsAt, sample.resetsAt) {
                guard sample.usedPercent > last.usedPercent else { return }
                sample.resetsAt = last.resetsAt
            }
            samples.append(sample)
        }
        return samples
    }

    private static func isSameReset(_ lhs: Date?, _ rhs: Date?) -> Bool {
        guard let lhs, let rhs else { return lhs == rhs }
        return abs(lhs.timeIntervalSince(rhs)) <= resetTolerance
    }

    func actors() throws -> [Int: UsageActor] {
        let rows = try database.query("SELECT id, session, agent, project, agent_type FROM actors") { row in
            (
                row.int(0),
                UsageActor(
                    session: row.text(1) ?? "", agent: row.text(2) ?? "", project: row.text(3) ?? "",
                    agentType: row.text(4))
            )
        }
        return Dictionary(uniqueKeysWithValues: rows)
    }

    func titles() throws -> [String: String] {
        let rows = try database.query("SELECT session, title FROM titles") { ($0.text(0) ?? "", $0.text(1) ?? "") }
        return Dictionary(uniqueKeysWithValues: rows)
    }

    private func date(ofSlot slot: Int) -> Date {
        Timestamp.date(Int64(slot) * Int64(Self.slotMilliseconds))
    }

    /// 按（来源，模型）分组的合计。
    private func aggregates(in interval: DateInterval, models: Set<String>?) throws -> [AggregateRow] {
        try cache.rows(for: AggregateCache.Key(interval: interval, models: models)) {
            try loadAggregates(in: interval, models: models)
        }
    }

    private func loadAggregates(in interval: DateInterval, models: Set<String>?) throws -> [AggregateRow] {
        let filter = Self.filter(interval, models)
        let sql = """
            SELECT g.*, a.session FROM (
                SELECT actor, model, \(Accumulator.columns) FROM events WHERE \(filter.sql) GROUP BY 1, 2
            ) g JOIN actors a ON a.id = g.actor
            """
        let sessionColumn: Int32 = 12
        return try database.query(sql, filter.values) { row in
            let group = Accumulator.read(row, from: 2)
            return AggregateRow(
                actor: row.int(0), session: row.text(sessionColumn) ?? "", model: row.text(1) ?? "",
                totals: group.totals, latest: group.latest)
        }
    }
}
