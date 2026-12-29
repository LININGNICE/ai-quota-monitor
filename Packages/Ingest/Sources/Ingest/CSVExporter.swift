import Contracts
import Foundation
import SQLiteKit

/// 导出明细为 UTF-8（带 BOM）的 CSV。
struct CSVExporter {
    private static let byteOrderMark = "\u{FEFF}"
    private static let lineEnd = "\r\n"
    private static let flushThreshold = 1 << 20
    private static let header = [
        "时间", "模型", "项目", "会话", "Agent 类型", "输入", "输出", "缓存读取", "5 分钟缓存写入", "1 小时缓存写入", "费用（美元）",
    ]
    private static let formulaPrefixes: Set<Unicode.Scalar> = ["=", "+", "-", "@", "\t", "\r"]
    private static let tokenColumns: ClosedRange<Int32> = 3...7
    private static let costColumn: Int32 = 8

    let database: Database

    /// 文本字段：防公式注入，并按需加引号。
    static func escape(_ text: String) -> String {
        var value = text
        if let first = value.unicodeScalars.first, formulaPrefixes.contains(first) { value = "'" + value }
        let needsQuotes = value.unicodeScalars.contains { ",\"\r\n".unicodeScalars.contains($0) }
        return needsQuotes ? "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : value
    }

    func export(in interval: DateInterval, models: Set<String>?, to url: URL) throws -> Int {
        let queries = UsageQueries(database: database)
        let actors = try queries.actors()
        let titles = try queries.titles()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        let temporary = url.deletingLastPathComponent().appendingPathComponent(".export-\(UUID().uuidString)")
        try Data().write(to: temporary)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let handle = try FileHandle(forWritingTo: temporary)
        defer { try? handle.close() }

        var text = Self.byteOrderMark + Self.header.map(Self.escape).joined(separator: ",") + Self.lineEnd
        var count = 0
        let filter = UsageQueries.filter(interval, models)
        let statement = try database.statement(
            """
            SELECT ts, model, actor, input, output, cache_read, write_5m, write_1h, cost
            FROM events WHERE \(filter.sql) ORDER BY ts
            """)
        try statement.bind(filter.values)
        defer { statement.reset() }
        while try statement.step() {
            let actor = actors[statement.int(2)]
            var fields = [
                formatter.string(from: Timestamp.date(Int64(statement.int(0)))),
                Self.escape(statement.text(1) ?? ""),
                Self.escape(actor?.project ?? ""),
                Self.escape(Labels.session(id: actor?.session ?? "", title: titles[actor?.session ?? ""])),
                Self.escape(actor?.typeTitle ?? ""),
            ]
            fields += Self.tokenColumns.map { String(statement.int($0)) }
            fields.append(statement.optionalDouble(Self.costColumn).map { String(format: "%.6f", $0) } ?? "")
            text += fields.joined(separator: ",") + Self.lineEnd
            count += 1
            if text.utf8.count >= Self.flushThreshold {
                try handle.write(contentsOf: Data(text.utf8))
                text = ""
            }
        }
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
        guard rename(temporary.path, url.path) == 0 else {
            throw UserFacingError(title: "导出失败。", suggestion: "请换一个可写入的位置后重试。")
        }
        return count
    }
}
