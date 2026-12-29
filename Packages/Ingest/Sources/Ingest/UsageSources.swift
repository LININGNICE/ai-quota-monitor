import Darwin
import Foundation

/// 各家用量记录的位置。目录不存在就当作没有用过。
public struct UsageSources: Sendable {
    private static let antigravityFolders = ["antigravity", "antigravity-cli"]
    private static let transcript = ".system_generated/logs/transcript.jsonl"

    /// Claude Code 的对话记录目录，通常是 `~/.claude/projects`。
    public var claudeProjects: URL
    /// Codex 的数据目录，通常是 `~/.codex`。
    public var codex: URL?
    /// Antigravity 的对话目录。
    public var antigravity: [URL] = []
    /// DeepSeek 命令行工具的会话统计目录。
    public var deepSeek: URL?
    /// Ollama 的日志目录。
    public var ollama: URL?

    /// 只读 Claude Code 的记录。
    public init(claudeProjects: URL) { self.claudeProjects = claudeProjects }

    /// 读取全部几家的记录；除了 Claude 都用默认位置。
    public init(claudeProjects: URL, home: URL) {
        self.init(claudeProjects: claudeProjects)
        codex = home.appending(path: ".codex")
        antigravity = Self.antigravityFolders.map { home.appending(path: ".gemini/\($0)/brain") }
        deepSeek = home.appending(path: ".dsh/storages/session_projcache/sessions")
        ollama = home.appending(path: ".ollama/logs")
    }

    /// 列出现有的全部记录文件。
    func files() -> [LogFile] {
        var files = Self.search(claudeProjects, kind: .claude) { $0.hasSuffix(".jsonl") }
        if let codex {
            for folder in ["sessions", "archived_sessions"] {
                files += Self.search(codex.appending(path: folder), kind: .codex) {
                    $0.hasSuffix(".jsonl") || $0.hasSuffix(".jsonl.zst")
                }
            }
            let titles = codex.appending(path: "session_index.jsonl").path
            files += [LogFile(path: titles, kind: .codexTitles)].compactMap { $0 }
        }
        for folder in antigravity {
            // 对话目录里还有大量附件，只看记录文件。
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            files += names.compactMap {
                LogFile(path: "\(folder.path)/\($0)/\(Self.transcript)", kind: .antigravity)
            }
        }
        if let deepSeek { files += Self.search(deepSeek, kind: .deepSeek) { $0.hasSuffix(".json") } }
        if let ollama {
            files += Self.search(ollama, kind: .ollama) { $0.hasPrefix("server") && $0.hasSuffix(".log") }
        }
        return files
    }

    /// 递归查找文件名符合条件的文件。
    private static func search(_ directory: URL, kind: LogKind, matching: (String) -> Bool) -> [LogFile] {
        guard let root = strdup(directory.path) else { return [] }
        defer { free(root) }
        var roots: [UnsafeMutablePointer<CChar>?] = [root, nil]
        guard let tree = fts_open(&roots, FTS_PHYSICAL | FTS_COMFOLLOW | FTS_NOCHDIR, nil) else { return [] }
        defer { fts_close(tree) }
        var files: [LogFile] = []
        while let entry = fts_read(tree) {
            guard Int32(entry.pointee.fts_info) == FTS_F, let status = entry.pointee.fts_statp else { continue }
            let path = String(cString: entry.pointee.fts_path)
            guard matching((path as NSString).lastPathComponent) else { continue }
            files.append(LogFile(path: path, kind: kind, status: status.pointee))
        }
        return files
    }
}
