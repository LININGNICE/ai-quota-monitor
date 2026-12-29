import Contracts
import Foundation
import SQLiteKit

/// 用 SQLite 保存额度历史。
public actor QuotaHistoryDatabase: QuotaHistoryStore {
    private static let filePermissions = 0o600
    /// 官方重置时间会有小幅抖动，相差在此以内视为同一周期。
    private static let resetJitter: TimeInterval = 300
    private static let schema = """
        CREATE TABLE IF NOT EXISTS samples (
            window_id TEXT NOT NULL, at REAL NOT NULL, percent REAL NOT NULL, resets_at REAL,
            UNIQUE (window_id, at));
        CREATE TABLE IF NOT EXISTS latest_by_vendor (vendor TEXT PRIMARY KEY, snapshot TEXT NOT NULL);
        """
    /// 1.0 版只有 Claude，最近一次读数放在 `latest` 表里；搬过来以后旧表不再使用。
    private static let legacyLatest = "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'latest'"

    private struct Row {
        var rowID: Int
        var at: Double
        var percent: Double
        var resetsAt: Double?
    }

    private let database: Database

    /// 打开数据库，父目录不存在时自动创建。
    public init(databaseURL: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: Self.filePermissions]
        if !manager.fileExists(atPath: databaseURL.path) {
            manager.createFile(atPath: databaseURL.path, contents: nil, attributes: attributes)
        }
        try manager.setAttributes(attributes, ofItemAtPath: databaseURL.path)
        database = try Database(path: databaseURL.path)
        try database.execute(Self.schema)
        let legacy = try database.query(Self.legacyLatest) { $0.int(0) }
        if !legacy.isEmpty {
            try database.run(
                "INSERT OR IGNORE INTO latest_by_vendor (vendor, snapshot) SELECT ?, snapshot FROM latest",
                [.text(AIVendor.claude.rawValue)])
        }
    }

    /// 追加一家的一次官方读数；连续不变的读数只保留首尾两条。
    public func append(_ snapshot: QuotaSnapshot, for vendor: AIVendor) async throws {
        let json = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
        let at = snapshot.takenAt.timeIntervalSince1970
        try database.transaction {
            for window in snapshot.windows {
                try insert(window, at: at)
            }
            try database.run(
                "INSERT OR REPLACE INTO latest_by_vendor (vendor, snapshot) VALUES (?, ?)",
                [.text(vendor.rawValue), .text(json)])
        }
    }

    /// 查询某个窗口在时间段内的采样，按时间升序。
    public func samples(windowID: String, in interval: DateInterval) async throws -> [QuotaSample] {
        let sql = """
            SELECT at, percent, resets_at FROM samples
            WHERE window_id = ? AND at >= ? AND at <= ? ORDER BY at
            """
        let values: [SQLiteValue] = [
            .text(windowID), .real(interval.start.timeIntervalSince1970), .real(interval.end.timeIntervalSince1970),
        ]
        return try database.query(sql, values) { row in
            QuotaSample(
                windowID: windowID, at: Date(timeIntervalSince1970: row.double(0)), usedPercent: row.double(1),
                resetsAt: row.optionalDouble(2).map(Date.init(timeIntervalSince1970:)), source: .official)
        }
    }

    /// 某一家最近一次读数。
    public func latest(for vendor: AIVendor) async throws -> QuotaSnapshot? {
        let sql = "SELECT snapshot FROM latest_by_vendor WHERE vendor = ?"
        let rows = try database.query(sql, [.text(vendor.rawValue)]) { $0.text(0) }
        guard let json = rows.first ?? nil else { return nil }
        return try JSONDecoder().decode(QuotaSnapshot.self, from: Data(json.utf8))
    }

    private func insert(_ window: QuotaWindow, at: Double) throws {
        let resetsAt = window.resetsAt?.timeIntervalSince1970
        // 按写入顺序取最后两条；系统时间被往回调时不做压缩。
        let recent = try database.query(
            "SELECT rowid, at, percent, resets_at FROM samples WHERE window_id = ? ORDER BY rowid DESC LIMIT 2",
            [.text(window.id)]
        ) { row in
            Row(rowID: row.int(0), at: row.double(1), percent: row.double(2), resetsAt: row.optionalDouble(3))
        }
        if recent.count == 2, at >= recent[0].at, recent[0].at >= recent[1].at,
            recent.allSatisfy({ $0.percent == window.usedPercent && Self.samePeriod($0.resetsAt, resetsAt) })
        {
            try database.run("DELETE FROM samples WHERE rowid = ?", [.int(recent[0].rowID)])
        }
        try database.run(
            "INSERT OR REPLACE INTO samples (window_id, at, percent, resets_at) VALUES (?, ?, ?, ?)",
            [.text(window.id), .real(at), .real(window.usedPercent), .optional(resetsAt)])
    }

    private static func samePeriod(_ lhs: Double?, _ rhs: Double?) -> Bool {
        guard let lhs, let rhs else { return lhs == nil && rhs == nil }
        return abs(lhs - rhs) <= resetJitter
    }
}
