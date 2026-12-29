import Contracts
import Foundation
import SQLiteKit

/// 把解析结果写入数据库；每个文件一个事务。
struct UsageWriter {
    let database: Database
    let prices: any PriceBook

    /// 全部已读文件的状态。
    func fileStates() throws -> [String: FileState] {
        let rows = try database.query("SELECT path, inode, size, position, state FROM files") { row in
            (
                row.text(0) ?? "",
                FileState(
                    inode: Int64(row.int(1)), size: Int64(row.int(2)), offset: Int64(row.int(3)), state: row.text(4))
            )
        }
        return Dictionary(rows, uniquingKeysWith: { _, last in last })
    }

    /// 提交一个文件的结果，返回各家新增或更新的请求数。
    func commit(_ result: FileResult) throws -> [AIVendor: Int] {
        try database.transaction {
            var written: [AIVendor: Int] = [:]
            var actorIDs: [String: Int] = [:]
            for event in result.content.events where try upsert(event, actorIDs: &actorIDs) {
                written[ModelID.vendor(event.model), default: 0] += 1
            }
            for title in result.content.titles {
                try save(title)
            }
            for reading in result.content.readings {
                try save(reading)
            }
            try database.run(
                "INSERT OR REPLACE INTO files(path, inode, size, position, state) VALUES(?, ?, ?, ?, ?)",
                [
                    .text(result.file.path), .integer(result.file.inode), .integer(result.file.size),
                    .integer(result.offset), .optional(result.state),
                ])
            return written
        }
    }

    /// 写入或合并一次请求；内容没有变化时返回 false。
    private func upsert(_ event: ParsedEvent, actorIDs: inout [String: Int]) throws -> Bool {
        let existing = try stored(messageID: event.messageID, requestID: event.requestID)
        let merged = existing.map { $0.merged(with: event) } ?? event
        if let existing, unchanged(existing, merged) { return false }
        let tokens = merged.tokens
        try database.run(
            """
            INSERT OR REPLACE INTO events(message_id, request_id, ts, model, actor, input, output, cache_read,
                write_5m, write_1h, fast, cost, saved) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            [
                .text(merged.messageID), .text(merged.requestID), .integer(merged.milliseconds), .text(merged.model),
                .int(try actorID(of: merged, cache: &actorIDs)), .int(tokens.input), .int(tokens.output),
                .int(tokens.cacheRead), .int(tokens.cacheWrite5m), .int(tokens.cacheWrite1h),
                .int(merged.isFast ? 1 : 0),
            ] + CostBook.amounts(model: merged.model, tokens: tokens, isFast: merged.isFast, prices: prices))
        return true
    }

    private func unchanged(_ old: ParsedEvent, _ new: ParsedEvent) -> Bool {
        old.tokens == new.tokens && old.milliseconds == new.milliseconds && old.isFast == new.isFast
            && old.sessionID == new.sessionID && old.agentID == new.agentID
    }

    private func stored(messageID: String, requestID: String) throws -> ParsedEvent? {
        try database.query(
            """
            SELECT e.ts, e.model, a.session, a.project, a.agent, a.agent_type, e.input, e.output, e.cache_read,
                e.write_5m, e.write_1h, e.fast
            FROM events e JOIN actors a ON a.id = e.actor WHERE e.message_id = ? AND e.request_id = ?
            """,
            [.text(messageID), .text(requestID)]
        ) { row in
            ParsedEvent(
                messageID: messageID, requestID: requestID, milliseconds: Int64(row.int(0)),
                model: row.text(1) ?? "", sessionID: row.text(2) ?? "", project: row.text(3) ?? "",
                agentID: row.text(4) ?? "", agentType: row.text(5),
                tokens: TokenCounts(
                    input: row.int(6), output: row.int(7), cacheRead: row.int(8), cacheWrite5m: row.int(9),
                    cacheWrite1h: row.int(10)),
                isFast: row.int(11) != 0)
        }.first
    }

    private func actorID(of event: ParsedEvent, cache: inout [String: Int]) throws -> Int {
        let key = "\(event.sessionID)\u{0}\(event.agentID)\u{0}\(event.project)"
        if let cached = cache[key] { return cached }
        let identity: [SQLiteValue] = [.text(event.sessionID), .text(event.agentID), .text(event.project)]
        try database.run(
            """
            INSERT INTO actors(session, agent, project, agent_type) VALUES(?, ?, ?, ?)
            ON CONFLICT(session, agent, project) DO UPDATE SET
                agent_type = COALESCE(excluded.agent_type, actors.agent_type)
            """, identity + [.optional(event.agentType)])
        let ids = try database.query(
            "SELECT id FROM actors WHERE session = ? AND agent = ? AND project = ?", identity
        ) { $0.int(0) }
        let id = ids.first ?? 0
        cache[key] = id
        return id
    }

    private func save(_ reading: ParsedReading) throws {
        try database.run(
            "INSERT OR IGNORE INTO readings(window_id, ts, percent, resets_at) VALUES(?, ?, ?, ?)",
            [
                .text(reading.windowID), .integer(reading.milliseconds), .real(reading.percent),
                reading.resetsAt.map(SQLiteValue.integer) ?? .null,
            ])
    }

    private func save(_ title: ParsedTitle) throws {
        try database.run(
            """
            INSERT INTO titles(session, title, rank) VALUES(?, ?, ?)
            ON CONFLICT(session) DO UPDATE SET title = excluded.title, rank = excluded.rank
            WHERE excluded.rank >= titles.rank
            """, [.text(title.sessionID), .text(title.title), .int(title.rank)])
    }
}
