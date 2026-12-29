import Darwin
import Foundation
import Zstd

/// 一个文件本次读到的内容。
struct FileResult: Sendable {
    var file: LogFile
    /// 已处理到的偏移（最后一个完整换行之后）。
    var offset: Int64
    /// 见 ``FileState/state``。
    var state: String?
    var content: ParsedContent
}

/// 分块读取文件并按行解析，不把整个文件载入内存。
enum LogReader {
    private static let chunkSize = 4 << 20
    private static let newline: Int32 = 0x0A
    private static let subagentMarker = "/subagents/"

    /// 读取一个任务；文件打不开或还没写完时返回 nil，下次再试。
    static func read(_ job: FileJob, progress: ProgressReporter) throws -> FileResult? {
        if job.file.isCompressed { return try readCompressed(job, progress: progress) }
        if job.file.kind == .deepSeek { return readDocument(job, progress: progress) }
        let descriptor = open(job.file.path, O_RDONLY)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }

        var position = validStart(of: job, descriptor: descriptor)
        var parser = parser(for: job.file, state: position > 0 ? job.state : nil)
        var buffer = LineBuffer(capacity: chunkSize)
        defer { buffer.release() }
        var consumed = position

        while position < job.file.size {
            try Task.checkCancellation()
            let count = buffer.fill(from: descriptor, at: position, limit: job.file.size - position)
            guard count > 0 else { break }
            position += Int64(count)
            consumed += Int64(buffer.drainLines(newline: newline) { parser.consume($0) })
            progress.advance(bytes: Int64(count))
        }
        return result(job.file, offset: consumed, parser: parser)
    }

    /// 压缩文件只能从头读。
    private static func readCompressed(_ job: FileJob, progress: ProgressReporter) throws -> FileResult? {
        var parser = parser(for: job.file, state: nil)
        var buffer = LineBuffer(capacity: chunkSize)
        defer { buffer.release() }
        do {
            try Zstd.decompress(fileAt: job.file.path) { bytes in
                try Task.checkCancellation()
                buffer.append(bytes)
                _ = buffer.drainLines(newline: newline) { parser.consume($0) }
            }
        } catch is ZstdError {
            return nil
        }
        buffer.drainRest { parser.consume($0) }
        progress.advance(bytes: job.file.size)
        return result(job.file, offset: job.file.size, parser: parser)
    }

    /// 整个文件是一个 JSON。
    private static func readDocument(_ job: FileJob, progress: ProgressReporter) -> FileResult? {
        guard let data = FileManager.default.contents(atPath: job.file.path) else { return nil }
        var parser = parser(for: job.file, state: nil)
        data.withUnsafeBytes { parser.consume($0) }
        progress.advance(bytes: job.file.size)
        return result(job.file, offset: job.file.size, parser: parser)
    }

    private static func parser(for file: LogFile, state: String?) -> any LogParser {
        switch file.kind {
        case .claude: ClaudeParser(acceptsTitles: !file.path.contains(subagentMarker))
        case .codex: CodexParser(state: state)
        case .codexTitles: CodexTitleParser()
        case .antigravity: AntigravityParser(path: file.path, state: state)
        case .deepSeek: DeepSeekParser(path: file.path)
        case .ollama: OllamaParser()
        }
    }

    private static func result(_ file: LogFile, offset: Int64, parser: any LogParser) -> FileResult {
        let state = file.isAppendOnly ? parser.state : String(file.modified)
        return FileResult(file: file, offset: offset, state: state, content: parser.content)
    }

    /// 续读位置前一个字节必须是换行，否则说明文件被改写过，从头读。
    private static func validStart(of job: FileJob, descriptor: Int32) -> Int64 {
        guard job.startOffset > 0 else { return 0 }
        var previous: UInt8 = 0
        let count = pread(descriptor, &previous, 1, job.startOffset - 1)
        return count == 1 && Int32(previous) == newline ? job.startOffset : 0
    }
}

/// 可增长的行缓冲区。
struct LineBuffer {
    private var base: UnsafeMutableRawPointer
    private var capacity: Int
    private var length = 0
    /// 已确认不含换行的前缀长度，避免超长行被反复扫描。
    private var scanned = 0

    init(capacity: Int) {
        self.capacity = capacity
        base = .allocate(byteCount: capacity, alignment: 1)
    }

    func release() { base.deallocate() }

    /// 从文件追加读取，缓冲区满时扩容。
    mutating func fill(from descriptor: Int32, at position: Int64, limit: Int64) -> Int {
        if length == capacity { grow() }
        let wanted = Int(min(Int64(capacity - length), limit))
        let count = pread(descriptor, base + length, wanted, position)
        length += max(0, count)
        return count
    }

    /// 追加已经在内存里的内容。
    mutating func append(_ bytes: UnsafeRawBufferPointer) {
        while capacity - length < bytes.count { grow() }
        if let source = bytes.baseAddress { (base + length).copyMemory(from: source, byteCount: bytes.count) }
        length += bytes.count
    }

    /// 处理末尾没有换行的一行。
    mutating func drainRest(_ body: (UnsafeRawBufferPointer) -> Void) {
        guard length > 0 else { return }
        body(UnsafeRawBufferPointer(start: base, count: length))
        length = 0
        scanned = 0
    }

    /// 依次处理完整的行，返回处理掉的字节数（含换行）。
    mutating func drainLines(newline: Int32, _ body: (UnsafeRawBufferPointer) -> Void) -> Int {
        var lineStart = 0
        var searchFrom = scanned
        while let hit = memchr(base + searchFrom, newline, length - searchFrom) {
            let end = base.distance(to: UnsafeMutableRawPointer(hit))
            body(UnsafeRawBufferPointer(start: base + lineStart, count: end - lineStart))
            lineStart = end + 1
            searchFrom = lineStart
        }
        if lineStart > 0 {
            length -= lineStart
            memmove(base, base + lineStart, length)
        }
        scanned = length
        return lineStart
    }

    private mutating func grow() {
        let larger = UnsafeMutableRawPointer.allocate(byteCount: capacity * 2, alignment: 1)
        larger.copyMemory(from: base, byteCount: length)
        base.deallocate()
        base = larger
        capacity *= 2
    }
}
