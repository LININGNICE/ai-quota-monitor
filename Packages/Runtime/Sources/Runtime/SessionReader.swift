import Foundation

/// `sessions/<pid>.json` 里的一个会话。
struct SessionRecord {
    let sessionID: String
    let pid: Int32
    let directory: String
    let status: String
    let name: String?
    let entrypoint: String?
    let startedAt: Date?
    let statusUpdatedAt: Date?
}

/// 读取仍然存活的会话。
struct SessionReader {
    private static let startTolerance: TimeInterval = 5
    private static let millisecondsPerSecond = 1000.0

    let directory: URL
    let inspector: any ProcessInspecting
    let ownPID: Int32

    /// 每个会话编号只保留启动最晚的一条。
    func liveSessions() -> [SessionRecord] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let records = names.filter { $0.hasSuffix(".json") }
            .compactMap { record(directory.appendingPathComponent($0)) }
        let unique = Dictionary(records.map { ($0.sessionID, $0) }) { first, second in
            (first.startedAt ?? .distantPast) >= (second.startedAt ?? .distantPast) ? first : second
        }
        return Array(unique.values)
    }

    private func record(_ file: URL) -> SessionRecord? {
        guard let json = JSONFile.object(at: file),
            let pid = (json["pid"] as? NSNumber)?.int32Value,
            let sessionID = json["sessionId"] as? String, !sessionID.isEmpty,
            let process = inspector.process(pid), process.parentPID != ownPID
        else {
            return nil
        }
        let startedAt = date(json["startedAt"])
        let procStart = (json["procStart"] as? String).flatMap(Self.parseProcStart)
        let matches = [procStart, startedAt].compactMap { $0 }
            .contains { abs($0.timeIntervalSince(process.startedAt)) <= Self.startTolerance }
        guard matches else {
            return nil
        }
        return SessionRecord(
            sessionID: sessionID, pid: pid, directory: json["cwd"] as? String ?? "",
            status: json["status"] as? String ?? "", name: json["name"] as? String,
            entrypoint: json["entrypoint"] as? String, startedAt: startedAt,
            statusUpdatedAt: date(json["statusUpdatedAt"]))
    }

    private func date(_ value: Any?) -> Date? {
        (value as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / Self.millisecondsPerSecond) }
    }

    /// 解析 UTC 时间，例如 `Sat Dec 26 00:53:45 2026`。
    static func parseProcStart(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return formatter.date(from: text.split(separator: " ").joined(separator: " "))
    }
}
