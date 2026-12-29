import Foundation

/// 仍在运行的子 Agent。
struct SubagentRecord {
    let id: String
    let transcript: URL
    let stamp: FileStamp
    let agentType: String
    let description: String?
    let declaredModel: String?
}

/// 扫描一个会话的子 Agent 目录。
struct SubagentScanner {
    private struct Meta {
        let stamp: FileStamp
        let json: [String: Any]
    }

    private static let prefix = "agent-"
    private static let suffix = ".jsonl"
    private static let unknownType = "agent"

    private var metaCache: [String: Meta] = [:]

    /// 返回未完成、未被停止且最近 `window` 秒内有写入的子 Agent。
    mutating func running(in sessionDirectory: URL, now: Date, window: TimeInterval) -> [SubagentRecord] {
        let root = sessionDirectory.appendingPathComponent("subagents")
        let workflows = root.appendingPathComponent("workflows")
        let folders = [root] + names(workflows).map { workflows.appendingPathComponent($0) }
        return folders.flatMap { folder in
            names(folder)
                .filter { $0.hasPrefix(Self.prefix) && $0.hasSuffix(Self.suffix) }
                .compactMap { record(folder.appendingPathComponent($0), now: now, window: window) }
        }
    }

    private func names(_ directory: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    }

    private mutating func record(_ transcript: URL, now: Date, window: TimeInterval) -> SubagentRecord? {
        guard let stamp = FileStamp(transcript), now.timeIntervalSince(stamp.modified) <= window else {
            return nil
        }
        let meta = metadata(transcript.deletingPathExtension().appendingPathExtension("meta.json"))
        if isSet(meta["finished"]) || isSet(meta["stoppedByUser"]) {
            return nil
        }
        let name = transcript.deletingPathExtension().lastPathComponent
        return SubagentRecord(
            id: String(name.dropFirst(Self.prefix.count)), transcript: transcript, stamp: stamp,
            agentType: meta["agentType"] as? String ?? Self.unknownType,
            description: meta["description"] as? String, declaredModel: meta["model"] as? String)
    }

    private func isSet(_ value: Any?) -> Bool {
        (value as? Bool) == true
    }

    private mutating func metadata(_ url: URL) -> [String: Any] {
        guard let stamp = FileStamp(url) else {
            return [:]
        }
        if let cached = metaCache[url.path], cached.stamp == stamp {
            return cached.json
        }
        // 写到一半时解析失败，不缓存，下次再读。
        guard let json = JSONFile.object(at: url) else {
            return [:]
        }
        metaCache[url.path] = Meta(stamp: stamp, json: json)
        return json
    }
}
