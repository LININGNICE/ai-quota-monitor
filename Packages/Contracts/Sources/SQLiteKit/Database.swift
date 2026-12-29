import Foundation
import SQLite3

/// SQLite 错误。
public struct SQLiteError: Error, CustomStringConvertible, Sendable {
    /// SQLite 返回码。
    public let code: Int32
    /// 错误说明。
    public let message: String
    /// 可读描述。
    public var description: String { "SQLite \(code): \(message)" }
}

/// 绑定到语句的值。
public enum SQLiteValue: Hashable, Sendable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)

    /// 可空字符串。
    public static func optional(_ value: String?) -> SQLiteValue { value.map(SQLiteValue.text) ?? .null }
    /// 可空小数。
    public static func optional(_ value: Double?) -> SQLiteValue { value.map(SQLiteValue.real) ?? .null }
    /// 整数。
    public static func int(_ value: Int) -> SQLiteValue { .integer(Int64(value)) }
}

/// 系统自带 SQLite 的轻量封装。不是线程安全的，请放在 actor 里使用。
public final class Database {
    private static let busyTimeoutMilliseconds: Int32 = 5_000
    private var handle: OpaquePointer?
    private var cache: [String: Statement] = [:]

    /// 打开（必要时创建）数据库，启用 WAL。
    public init(path: String) throws {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let code = sqlite3_open_v2(path, &handle, flags, nil)
        guard code == SQLITE_OK else {
            let error = SQLiteError(code: code, message: handle.map { String(cString: sqlite3_errmsg($0)) } ?? path)
            sqlite3_close_v2(handle)
            handle = nil
            throw error
        }
        sqlite3_busy_timeout(handle, Self.busyTimeoutMilliseconds)
        try execute("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA temp_store=MEMORY;")
    }

    deinit {
        cache.removeAll()
        sqlite3_close_v2(handle)
    }

    /// 执行一条或多条不需要参数的语句。
    public func execute(_ sql: String) throws {
        let code = sqlite3_exec(handle, sql, nil, nil, nil)
        guard code == SQLITE_OK else { throw lastError(code) }
    }

    /// 取得预编译语句（按 SQL 文本缓存），并清空上次的绑定。
    public func statement(_ sql: String) throws -> Statement {
        if let cached = cache[sql] {
            cached.reset()
            return cached
        }
        var pointer: OpaquePointer?
        let code = sqlite3_prepare_v2(handle, sql, -1, &pointer, nil)
        guard code == SQLITE_OK, let pointer else { throw lastError(code) }
        let statement = Statement(pointer: pointer, database: self)
        cache[sql] = statement
        return statement
    }

    /// 执行带参数、不返回行的语句。
    public func run(_ sql: String, _ values: [SQLiteValue] = []) throws {
        let statement = try statement(sql)
        try statement.bind(values)
        while try statement.step() {}
        statement.reset()
    }

    /// 查询并逐行转换。
    public func query<T>(_ sql: String, _ values: [SQLiteValue] = [], map: (Statement) throws -> T) throws -> [T] {
        let statement = try statement(sql)
        try statement.bind(values)
        defer { statement.reset() }
        var rows: [T] = []
        while try statement.step() { rows.append(try map(statement)) }
        return rows
    }

    /// 在事务里执行；抛错时回滚。
    public func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    /// 数据库结构版本。
    public func userVersion() throws -> Int { try query("PRAGMA user_version") { $0.int(0) }.first ?? 0 }

    /// 设置数据库结构版本。
    public func setUserVersion(_ version: Int) throws { try execute("PRAGMA user_version = \(version)") }

    /// 上一条语句影响的行数。
    public var changes: Int { Int(sqlite3_changes(handle)) }

    fileprivate func lastError(_ code: Int32) -> SQLiteError {
        SQLiteError(code: code, message: handle.map { String(cString: sqlite3_errmsg($0)) } ?? "数据库未打开")
    }
}

/// 预编译语句。列号从 0 开始。
public final class Statement {
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private let pointer: OpaquePointer
    private unowned let database: Database

    fileprivate init(pointer: OpaquePointer, database: Database) {
        self.pointer = pointer
        self.database = database
    }

    deinit { sqlite3_finalize(pointer) }

    /// 按顺序绑定全部参数。
    public func bind(_ values: [SQLiteValue]) throws {
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let code =
                switch value {
                case .null: sqlite3_bind_null(pointer, index)
                case .integer(let number): sqlite3_bind_int64(pointer, index, number)
                case .real(let number): sqlite3_bind_double(pointer, index, number)
                case .text(let text): sqlite3_bind_text(pointer, index, text, -1, Self.transient)
                }
            guard code == SQLITE_OK else { throw database.lastError(code) }
        }
    }

    /// 前进一行；没有更多行时返回 false。
    public func step() throws -> Bool {
        let code = sqlite3_step(pointer)
        switch code {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw database.lastError(code)
        }
    }

    /// 重置语句并清空绑定。
    public func reset() {
        sqlite3_reset(pointer)
        sqlite3_clear_bindings(pointer)
    }

    /// 是否为 NULL。
    public func isNull(_ column: Int32) -> Bool { sqlite3_column_type(pointer, column) == SQLITE_NULL }
    /// 整数列。
    public func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(pointer, column)) }
    /// 小数列。
    public func double(_ column: Int32) -> Double { sqlite3_column_double(pointer, column) }
    /// 文本列；NULL 返回 nil。
    public func text(_ column: Int32) -> String? { sqlite3_column_text(pointer, column).map { String(cString: $0) } }
    /// 可空小数列。
    public func optionalDouble(_ column: Int32) -> Double? { isNull(column) ? nil : double(column) }
}
