import Foundation
import SQLiteKit

/// 数据库结构。只存用量、模型、项目路径、会话编号、标题与额度读数，不存任何对话内容。
enum UsageSchema {
    private static let version = 2
    private static let filePermissions = 0o600
    private static let definition = """
        CREATE TABLE IF NOT EXISTS files(
            path TEXT PRIMARY KEY, inode INTEGER NOT NULL, size INTEGER NOT NULL, position INTEGER NOT NULL,
            state TEXT);
        CREATE TABLE IF NOT EXISTS actors(
            id INTEGER PRIMARY KEY, session TEXT NOT NULL, agent TEXT NOT NULL, project TEXT NOT NULL,
            agent_type TEXT, UNIQUE(session, agent, project));
        CREATE TABLE IF NOT EXISTS events(
            message_id TEXT NOT NULL, request_id TEXT NOT NULL, ts INTEGER NOT NULL, model TEXT NOT NULL,
            actor INTEGER NOT NULL, input INTEGER NOT NULL, output INTEGER NOT NULL, cache_read INTEGER NOT NULL,
            write_5m INTEGER NOT NULL, write_1h INTEGER NOT NULL, fast INTEGER NOT NULL, cost REAL,
            saved REAL, UNIQUE(message_id, request_id));
        CREATE TABLE IF NOT EXISTS titles(session TEXT PRIMARY KEY, title TEXT NOT NULL, rank INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS readings(
            window_id TEXT NOT NULL, ts INTEGER NOT NULL, percent REAL NOT NULL, resets_at INTEGER,
            PRIMARY KEY(window_id, ts, percent)) WITHOUT ROWID;
        """
    /// 查询只读这个索引，不用回表，所以包含全部要合计的列。
    private static let index = """
        CREATE INDEX IF NOT EXISTS events_time ON events(
            ts, model, actor, input, output, cache_read, write_5m, write_1h, cost, saved);
        """

    /// 打开数据库，父目录自动创建，文件权限 0600。
    static func open(at url: URL) throws -> Database {
        let manager = FileManager.default
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: filePermissions]
        if !manager.fileExists(atPath: url.path) {
            manager.createFile(atPath: url.path, contents: nil, attributes: attributes)
        }
        try manager.setAttributes(attributes, ofItemAtPath: url.path)
        let database = try Database(path: url.path)
        try database.execute(definition)
        try upgrade(database)
        try database.execute(index)
        try database.setUserVersion(version)
        return database
    }

    /// 给 1.0 版的数据库补上新列，已有的数据全部保留。
    private static func upgrade(_ database: Database) throws {
        guard try !columns(of: "events", in: database).contains("saved") else { return }
        try database.transaction {
            if try !columns(of: "files", in: database).contains("state") {
                try database.execute("ALTER TABLE files ADD COLUMN state TEXT")
            }
            // 价格签名清掉以后会重算一遍费用，顺便填上省下的费用。
            try database.execute(
                """
                ALTER TABLE events ADD COLUMN saved REAL;
                DROP INDEX IF EXISTS events_time;
                DELETE FROM meta;
                """)
        }
    }

    private static func columns(of table: String, in database: Database) throws -> Set<String> {
        Set(try database.query("SELECT name FROM pragma_table_info(?)", [.text(table)]) { $0.text(0) ?? "" })
    }
}
