import Contracts
import Foundation
import SQLiteKit
import Testing

@testable import Ingest

private let codexFile = "../.codex/sessions/2026/03/10/rollout-1.jsonl"

private func codexLine(_ type: String, _ payload: String, time: String = "2026-03-10T10:00:00.000Z") -> String {
    #"{"timestamp":"\#(time)","type":"\#(type)","payload":{\#(payload)}}"#
}

private func settings(_ model: String, tier: String) -> String {
    let settings = #"{"model":"\#(model)","service_tier":"\#(tier)","cwd":"/work/codex"}"#
    return codexLine("event_msg", #""type":"thread_settings_applied","thread_settings":\#(settings)"#)
}

private func usage(_ id: String, model: String? = nil, input: Int = 1_000, cached: Int = 600, output: Int = 50)
    -> String
{
    let name = model.map { #""model":"\#($0)","# } ?? ""
    let counts = #""input_tokens":\#(input),"cached_input_tokens":\#(cached),"output_tokens":\#(output)"#
    return codexLine("token_usage_record", #""response_id":"\#(id)",\#(name)"usage":{\#(counts)}"#)
}

private func limits(_ percent: Double, resets: Int, time: String, id: String = "codex") -> String {
    let primary = #"{"used_percent":\#(percent),"window_minutes":10080,"resets_at":\#(resets)}"#
    let limits = #"{"limit_id":"\#(id)","primary":\#(primary),"secondary":null}"#
    return codexLine("event_msg", #""type":"token_count","info":null,"rate_limits":\#(limits)"#, time: time)
}

private let session = codexLine("session_meta", #""id":"s1","session_id":"s1","cwd":"/work/codex","source":"exec""#)

@Test func readsCodexUsage() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    let child =
        #""id":"a1","session_id":"s1","cwd":"/work/codex","source":{"subagent":{"thread_spawn":{"agent_role":"worker"}}}"#
    try box.write(
        [session, settings("gpt-6.3-astra", tier: "default"), usage("r1"), usage("r2", model: "gpt-6-luna")],
        to: codexFile)
    // 分出来的会话会抄进原会话的信息，只有第一条是自己的。
    try box.write(
        [codexLine("session_meta", child), session, settings("gpt-6.3-astra", tier: "priority"), usage("r3")],
        to: "../.codex/archived_sessions/rollout-2.jsonl")
    try box.write([#"{"id":"s1","thread_name":"改首页"}"#], to: "../.codex/session_index.jsonl")
    let store = try box.store()
    let summary = try await store.refresh { _ in }
    #expect(summary.eventsWritten == 3 && summary.vendors == [.gpt])
    let models = try await store.modelUsage(in: everything)
    #expect(Set(models.map(\.model)) == ["gpt-6.3-astra", "gpt-6-luna"])
    let totals = try await store.totals(in: everything, models: nil)
    #expect(totals.tokens == TokenCounts(input: 1_200, output: 150, cacheRead: 1_800))
    // 每次 400 + 600×0.5 + 50×2 = 800，快速模式 10 倍；缓存省下 600×0.5 = 300。
    #expect(abs(totals.costUSD - 0.0096) < 1e-9)
    #expect(abs(totals.cacheSavingsUSD - 0.0036) < 1e-9)
    let sessions = try await store.breakdown(.session, in: everything, models: nil, limit: 5)
    #expect(sessions.map(\.title) == ["改首页"] && sessions.first?.subtitle == "codex")
    let types = try await store.breakdown(.agentType, in: everything, models: nil, limit: 5)
    #expect(Set(types.map(\.id)) == ["main", "worker"])
}

@Test func resumesCodexWithEarlierSettings() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    try box.write([session, settings("gpt-6.3-astra", tier: "priority"), usage("r1")], to: codexFile)
    _ = try await box.store().refresh { _ in }
    try box.append(usage("r2") + "\n", to: codexFile)
    let store = try box.store()
    #expect(try await store.refresh { _ in }.eventsWritten == 1)
    #expect(try await store.modelUsage(in: everything).map(\.totals.requests) == [2])
    #expect(abs(try await store.totals(in: everything, models: nil).costUSD - 0.016) < 1e-9)
    #expect(try await store.breakdown(.session, in: everything, models: nil, limit: 5).count == 1)
}

/// 由 `zstd` 压缩的 Codex 会话：会话信息、模型设置、r1 和 r2 两次请求；末尾没有换行。
private func compressed(_ lines: [String]) throws -> Data {
    // 用不压缩的块拼出合法的 zstd 帧，测试就不需要外部工具。
    let content = Data(lines.joined(separator: "\n").utf8)
    try #require(content.count < 1 << 17)
    var frame = Data([0x28, 0xB5, 0x2F, 0xFD, 0xA0])
    withUnsafeBytes(of: UInt32(content.count).littleEndian) { frame.append(contentsOf: $0) }
    let header = UInt32(content.count) << 3 | 1
    withUnsafeBytes(of: header.littleEndian) { frame.append(contentsOf: $0.prefix(3)) }
    return frame + content
}

@Test func countsArchivedCodexSessionsOnce() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    let lines = [session, settings("gpt-6.3-astra", tier: "default"), usage("r1"), usage("r2")]
    try box.write(Array(lines.prefix(3)), to: codexFile)
    let store = try box.store()
    #expect(try await store.refresh { _ in }.eventsWritten == 1)
    // Codex 之后把同一个会话压缩存放；没写完的压缩文件下次再读。
    let plain = box.projects.appending(path: codexFile).standardizedFileURL
    let archive = plain.appendingPathExtension("zst")
    try FileManager.default.removeItem(at: plain)
    let data = try compressed(lines)
    try data.prefix(data.count - 40).write(to: archive)
    #expect(try await store.refresh { _ in }.filesRead == 0)
    try data.write(to: archive)
    #expect(try await store.refresh { _ in }.eventsWritten == 1)
    #expect(try await store.refresh { _ in }.filesRead == 0)
    #expect(try await store.totals(in: everything, models: nil).requests == 2)
}

@Test func cleansUpQuotaReadings() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    let time = { (minute: Int) in String(format: "2026-03-10T10:%02d:00.000Z", minute) }
    let reset = 1_773_700_000
    try box.write(
        [
            session, limits(10, resets: reset, time: time(0)), limits(10, resets: reset, time: time(1)),
            limits(99, resets: reset, time: time(2), id: "premium"), limits(12, resets: reset + 20, time: time(3)),
            limits(11, resets: reset, time: time(4)), limits(0, resets: reset + 600_000, time: time(5)),
        ], to: codexFile)
    let store = try box.store()
    _ = try await store.refresh { _ in }
    let readings = try await store.quotaReadings(windowID: "gpt:week", in: everything)
    #expect(readings.map(\.usedPercent) == [10, 12, 0])
    #expect(readings.map { Int($0.resetsAt?.timeIntervalSince1970 ?? 0) } == [reset, reset, reset + 600_000])
    #expect(try await store.quotaReadings(windowID: "gpt:session", in: everything).isEmpty)
}

@Test func readsAntigravityUsage() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    let step = { (index: Int, model: String) in
        #"{"step_index":\#(index),"created_at":"2026-03-10T10:00:00Z",\#(model)"input_tokens":100,"#
            + #""output_tokens":20,"cache_read_tokens":900}"#
    }
    let file = "../.gemini/antigravity-cli/brain/c1/.system_generated/logs/transcript.jsonl"
    try box.write(
        [
            step(1, #""model":"gemini-4-hydrogen-tiered-high","#), #"{"step_index":2,"type":"USER_INPUT"}"#,
            step(3, ""),
            step(4, #""model":"claude-opus-5-5-medium","#),
        ], to: file)
    let store = try box.store()
    #expect(try await store.refresh { _ in }.vendors == [.gemini])
    let usage = try await store.modelUsage(in: everything)
    let requests = Dictionary(uniqueKeysWithValues: usage.map { ($0.model, $0.totals.requests) })
    #expect(requests == ["gemini-4-hydrogen": 2, "antigravity:claude-opus-5-5": 1])
    #expect(try await store.totals(in: everything, models: nil).tokens.cacheRead == 2_700)
}

@Test func readsDeepSeekTotals() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    let file = "../.dsh/storages/session_projcache/sessions/session-1.json"
    let write = { (output: Int, last: Int) in
        let totals = #"{"uncachedInputTokens":5,"outputTokens":\#(output),"cacheReadTokens":7,"cacheWriteTokens":0}"#
        let rows =
            #""tokenUsage":{"val":{"totals":\#(totals)}},"timeContext":{"val":{"lastMessageTime":\#(last)}},"#
            + #""modelSelection":{"val":{"lastUsed":{"model":"deepseek-flash"}}},"title":{"val":"问题"}"#
        let identity = #"{"createdAt":1,"cwd":"/work/deep"}"#
        try box.write([#"{"record":{"identity":\#(identity),"#, #""rows":{\#(rows)}}}"#], to: file)
    }
    try write(10, 1_773_136_800_000)
    let store = try box.store()
    _ = try await store.refresh { _ in }
    try write(300, 1_773_140_400_000)
    #expect(try await store.refresh { _ in }.vendors == [.deepseek])
    let totals = try await store.totals(in: everything, models: nil)
    #expect(totals.requests == 1 && totals.tokens.output == 300)
    let session = try await store.breakdown(.session, in: everything, models: nil, limit: 1).first
    #expect(session?.title == "问题" && session?.subtitle == "deep")
}

@Test(arguments: [
    ("2026-03-09T00:59:00Z", false), ("2026-03-09T01:00:00Z", true), ("2026-03-09T04:00:00Z", false),
    ("2026-03-13T09:59:00Z", true), ("2026-03-14T02:00:00Z", false), ("2026-03-15T07:00:00Z", false),
])
func deepSeekPeakHours(time: String, expected: Bool) throws {
    #expect(DeepSeekParser.isPeak(try #require(Timestamp.milliseconds(time))) == expected)
}

@Test func readsOllamaRequests() throws {
    var parser = OllamaParser(timeZone: try #require(TimeZone(secondsFromGMT: 9 * 3_600)))
    let lines = [
        "time=x msg=load model=registry.ollama.ai/library/qwen3:8b\" x=1", "slot cached n_tokens = 12",
        "prompt eval time =     100.00 ms /    34 tokens", "       eval time =     200.00 ms /    56 tokens",
        #"[GIN] 2026/03/10 - 19:00:00 | 200 |  1.2s | 127.0.0.1 | POST     "/api/chat""#,
        #"[GIN] 2026/03/10 - 19:00:05 | 200 |  1.2ms | 127.0.0.1 | POST     "/api/show""#,
    ]
    for line in lines { Data(line.utf8).withUnsafeBytes { parser.consume($0) } }
    let event = try #require(parser.content.events.first)
    #expect(parser.content.events.count == 1 && event.model == "ollama:qwen3:8b")
    #expect(event.tokens == TokenCounts(input: 34, output: 56, cacheRead: 12))
    #expect(Timestamp.date(event.milliseconds) == utc("2026-03-10T10:00:00.000Z"))
}

@Test func upgradesTheOldDatabase() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    try box.write([assistant("m1", output: 0)], to: "p/a.jsonl")
    try FileManager.default.createDirectory(
        at: box.databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    do {
        let database = try Database(path: box.databaseURL.path)
        try database.execute(
            """
            CREATE TABLE files(
                path TEXT PRIMARY KEY, inode INTEGER NOT NULL, size INTEGER NOT NULL, position INTEGER NOT NULL);
            CREATE TABLE events(
                message_id TEXT NOT NULL, request_id TEXT NOT NULL, ts INTEGER NOT NULL, model TEXT NOT NULL,
                actor INTEGER NOT NULL, input INTEGER NOT NULL, output INTEGER NOT NULL, cache_read INTEGER NOT NULL,
                write_5m INTEGER NOT NULL, write_1h INTEGER NOT NULL, fast INTEGER NOT NULL, cost REAL,
                UNIQUE(message_id, request_id));
            CREATE INDEX events_time ON events(
                ts, model, actor, input, output, cache_read, write_5m, write_1h, cost);
            CREATE TABLE actors(
                id INTEGER PRIMARY KEY, session TEXT NOT NULL, agent TEXT NOT NULL, project TEXT NOT NULL,
                agent_type TEXT, UNIQUE(session, agent, project));
            CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
            INSERT INTO actors VALUES(1, 's', '', '/gone', NULL);
            INSERT INTO events VALUES('deleted', '', 1000, 'claude-opus-5-6', 1, 0, 0, 1000000, 0, 0, 0, 99);
            PRAGMA user_version = 1;
            """)
    }
    for _ in 0..<2 {
        let store = try box.store()
        _ = try await store.refresh { _ in }
        let totals = try await store.totals(in: everything, models: nil)
        #expect(totals.requests == 2)
        // 旧记录 100 万缓存读取按长提示词计价：花 5，省 5。
        #expect(abs(totals.costUSD - 5.0001) < 1e-9 && abs(totals.cacheSavingsUSD - 5) < 1e-9)
    }
}
