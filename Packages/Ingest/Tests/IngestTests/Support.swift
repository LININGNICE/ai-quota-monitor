import Contracts
import Foundation

@testable import Ingest

/// 固定价格：输入 1、输出 2、5 分钟写 3、1 小时写 4、缓存读 0.5（每百万）；快速模式和长提示词是 10 倍。
struct TestPrices: PriceBook {
    var scale = 1.0

    func price(for modelID: String) -> ModelPrice? {
        guard modelID.hasPrefix("claude-") || modelID.hasPrefix("gpt-6") else { return nil }
        let base = PriceRates(
            input: scale, output: 2 * scale, cacheWrite5m: 3 * scale, cacheWrite1h: 4 * scale, cacheRead: 0.5 * scale)
        let long = PriceRates(
            input: 10 * scale, output: 20 * scale, cacheWrite5m: 30 * scale, cacheWrite1h: 40 * scale,
            cacheRead: 5 * scale)
        return ModelPrice(base: base, fast: long, longPrompt: long, longPromptThreshold: 200_000)
    }
}

/// 临时目录里的一套记录与数据库。
struct Sandbox {
    let root: URL
    var projects: URL { root.appendingPathComponent("projects") }
    var databaseURL: URL { root.appendingPathComponent("db/usage.sqlite") }

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ingest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
    }

    func store(prices: TestPrices = TestPrices()) throws -> UsageStore {
        let sources = UsageSources(claudeProjects: projects, home: root)
        return try UsageStore(databaseURL: databaseURL, sources: sources, prices: prices)
    }

    /// 写入一个记录文件；`name` 相对于 Claude 的记录目录。
    func write(_ lines: [String], to name: String, trailingNewline: Bool = true) throws {
        let url = projects.appendingPathComponent(name).standardizedFileURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = lines.joined(separator: "\n") + (trailingNewline ? "\n" : "")
        try Data(text.utf8).write(to: url)
    }

    func append(_ text: String, to name: String) throws {
        let handle = try FileHandle(forWritingTo: projects.appendingPathComponent(name).standardizedFileURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

/// 构造一行 assistant 记录。
func assistant(
    _ id: String, time: String = "2026-03-10T10:00:00.000Z", model: String = "claude-opus-5-6",
    session: String = "session-aaaa-1111", cwd: String = "/work/alpha", agent: String? = nil,
    type: String? = nil, input: Int = 100, output: Int = 10, request: String? = "r"
) -> String {
    var extra = request.map { #","requestId":"\#($0)""# } ?? ""
    if let agent { extra += #","agentId":"\#(agent)""# }
    if let type { extra += #","attributionAgent":"\#(type)""# }
    return #"{"parentUuid":"p","message":{"model":"\#(model)","id":"\#(id)","usage":{"input_tokens":\#(input),"#
        + #""output_tokens":\#(output),"cache_read_input_tokens":0,"cache_creation_input_tokens":0}},"#
        + #""type":"assistant","timestamp":"\#(time)","sessionId":"\#(session)","cwd":"\#(cwd)"\#(extra)}"#
}

func titleLine(_ type: String, _ field: String, _ title: String) -> String {
    #"{"type":"\#(type)","\#(field)":"\#(title)","sessionId":"session-aaaa-1111"}"#
}

let everything = DateInterval(start: .distantPast, end: .distantFuture)

func utc(_ text: String) -> Date {
    Timestamp.date(Timestamp.milliseconds(text) ?? 0)
}
