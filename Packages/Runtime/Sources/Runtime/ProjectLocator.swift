import Foundation

/// 查找会话记录所在的项目目录，结果按会话缓存。
struct ProjectLocator {
    private struct Entry {
        let directories: [URL]
        let checkedAt: Date
    }

    /// 还没找到记录时的重查间隔。
    private static let missingRetry: TimeInterval = 10
    /// 已找到时的重查间隔，用来发现会话换了目录。
    private static let foundRetry: TimeInterval = 60

    let root: URL
    private var cache: [String: Entry] = [:]

    init(root: URL) {
        self.root = root
    }

    /// 含有该会话记录或子目录的项目目录。
    mutating func directories(of sessionID: String, now: Date) -> [URL] {
        if let entry = cache[sessionID] {
            let interval = entry.directories.isEmpty ? Self.missingRetry : Self.foundRetry
            if now.timeIntervalSince(entry.checkedAt) < interval {
                return entry.directories
            }
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        let found = names.map { root.appendingPathComponent($0) }.filter { directory in
            let session = directory.appendingPathComponent(sessionID)
            return FileStamp(session.appendingPathExtension("jsonl")) != nil || FileStamp(session) != nil
        }
        cache[sessionID] = Entry(directories: found, checkedAt: now)
        return found
    }
}
