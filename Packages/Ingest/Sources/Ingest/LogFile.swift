import Darwin
import Foundation

/// 记录的种类，决定怎么查找和解析。
enum LogKind: Sendable {
    case claude, codex, codexTitles, antigravity, deepSeek, ollama
}

/// 磁盘上的一个记录文件。
struct LogFile: Sendable {
    private static let compressedSuffix = ".zst"

    var path: String
    var kind: LogKind
    var inode: Int64
    var size: Int64
    /// 修改时间（毫秒）。
    var modified: Int64

    init(path: String, kind: LogKind, status: stat) {
        self.path = path
        self.kind = kind
        inode = Int64(bitPattern: UInt64(status.st_ino))
        size = Int64(status.st_size)
        modified = Int64(status.st_mtimespec.tv_sec) * 1_000 + Int64(status.st_mtimespec.tv_nsec) / 1_000_000
    }

    /// 单个文件；不存在或不是普通文件时为 nil。
    init?(path: String, kind: LogKind) {
        var status = stat()
        guard stat(path, &status) == 0, status.st_mode & S_IFMT == S_IFREG else { return nil }
        self.init(path: path, kind: kind, status: status)
    }

    /// Codex 会把旧会话压缩存放。
    var isCompressed: Bool { path.hasSuffix(Self.compressedSuffix) }

    /// 是否只在末尾追加，可以从上次的位置续读。其他文件有变化时整个重读。
    var isAppendOnly: Bool {
        switch kind {
        case .claude, .codex, .antigravity: !isCompressed
        case .codexTitles, .deepSeek, .ollama: false
        }
    }
}

/// 已经读过的文件位置。
struct FileState: Sendable {
    var inode: Int64
    var size: Int64
    var offset: Int64
    /// 续读需要的信息；整个重读的文件存的是修改时间。
    var state: String?
}

/// 一个需要读取的文件。
struct FileJob: Sendable {
    var file: LogFile
    var startOffset: Int64 = 0
    var state: String?

    /// 还没读的字节数。
    var pendingBytes: Int64 { max(0, file.size - startOffset) }

    /// 根据上次状态挑出有变化的文件，大文件排在前面以便并行均衡。
    static func plan(files: [LogFile], known: [String: FileState]) -> [FileJob] {
        files.compactMap { file -> FileJob? in
            guard let state = known[file.path], state.inode == file.inode, file.size >= state.size else {
                return FileJob(file: file)
            }
            guard file.isAppendOnly else {
                let isSame = file.size == state.size && state.state == String(file.modified)
                return isSame ? nil : FileJob(file: file)
            }
            return file.size == state.size ? nil : FileJob(file: file, startOffset: state.offset, state: state.state)
        }
        .sorted { $0.pendingBytes > $1.pendingBytes }
    }
}
