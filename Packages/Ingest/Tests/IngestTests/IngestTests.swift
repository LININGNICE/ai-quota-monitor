import Contracts
import Foundation
import Testing

@testable import Ingest

@Test func dedupesLinesAndCopiesAcrossFiles() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    try box.write([assistant("m1", output: 5), assistant("m1", output: 50)], to: "p/a.jsonl")
    try box.write(
        [assistant("m1", time: "2026-03-10T09:00:00.000Z", output: 7), assistant("m2", request: nil)],
        to: "p/a/subagents/deep/agent-1.jsonl")
    try box.write([assistant("ignored")], to: "p/a.jsonl.record")
    let store = try box.store()
    _ = try await store.refresh { _ in }
    let totals = try await store.totals(in: everything, models: nil)
    #expect(totals.requests == 2)
    #expect(totals.tokens.output == 60)
    #expect(try await store.earliestEvent() == utc("2026-03-10T09:00:00.000Z"))
}

@Test func resumesAfterHalfLine() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    let second = assistant("m2")
    let half = String(second.prefix(40))
    try box.write([assistant("m1"), half], to: "p/a.jsonl", trailingNewline: false)
    let store = try box.store()
    #expect(try await store.refresh { _ in }.eventsWritten == 1)
    #expect(try await store.refresh { _ in }.filesRead == 0)
    #expect(try await store.totals(in: everything, models: nil).requests == 1)
    try box.append(String(second.dropFirst(40)) + "\n", to: "p/a.jsonl")
    #expect(try await store.refresh { _ in }.eventsWritten == 1)
    #expect(try await store.totals(in: everything, models: nil).requests == 2)
}

@Test func rereadsTruncatedFileAndKeepsDeletedUsage() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    try box.write([assistant("m1"), assistant("m2")], to: "p/a.jsonl")
    let store = try box.store()
    _ = try await store.refresh { _ in }
    try box.write([assistant("m3")], to: "p/a.jsonl")
    #expect(try await store.refresh { _ in }.eventsWritten == 1)
    try FileManager.default.removeItem(at: box.projects.appendingPathComponent("p/a.jsonl"))
    _ = try await store.refresh { _ in }
    #expect(try await store.totals(in: everything, models: nil).requests == 3)
}

@Test func pricesLongPromptsUnknownModelsAndReprices() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    try box.write(
        [
            assistant("m1", input: 100_000, output: 0), assistant("m2", input: 300_000, output: 0),
            assistant("m3", model: "mystery-model"), assistant("m4", model: "<synthetic>"),
        ], to: "p/a.jsonl")
    var store = try box.store()
    _ = try await store.refresh { _ in }
    var totals = try await store.totals(in: everything, models: nil)
    #expect(totals.requests == 3)
    #expect(totals.unpricedRequests == 1)
    #expect(abs(totals.costUSD - 3.1) < 1e-9)
    store = try box.store(prices: TestPrices(scale: 2))
    totals = try await store.totals(in: everything, models: nil)
    #expect(abs(totals.costUSD - 6.2) < 1e-9)
}

@Test func parsesFallbackFieldOrderAndCacheDetail() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    let padding = String(repeating: "x", count: 2_000)
    let line =
        #"{"pad":"\#(padding)","type":"assistant","timestamp":"2026-03-10T10:00:00.5Z","message":{"id":"m1","#
        + #""model":"claude-haiku-4-5-20251001","usage":{"cache_creation_input_tokens":30,"speed":"fast","#
        + #""cache_creation":{"ephemeral_5m_input_tokens":10,"ephemeral_1h_input_tokens":20}}}}"#
    try box.write([line], to: "p/a.jsonl")
    let store = try box.store()
    _ = try await store.refresh { _ in }
    let usage = try await store.modelUsage(in: everything)
    #expect(usage.map(\.model) == ["claude-haiku-4-5"])
    #expect(usage.first?.totals.tokens == TokenCounts(cacheWrite5m: 10, cacheWrite1h: 20))
    #expect(usage.first?.lastUsed == utc("2026-03-10T10:00:00.500Z"))
}

@Test func progressEndsComplete() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    try box.write([assistant("m1")], to: "p/a.jsonl")
    let store = try box.store()
    let log = ProgressLog()
    _ = try await store.refresh { log.add($0) }
    #expect(log.last?.fraction == 1)
    #expect(log.last?.filesDone == 1)
    let attributes = try FileManager.default.attributesOfItem(atPath: box.databaseURL.path)
    #expect(attributes[.posixPermissions] as? Int == 0o600)
}

/// 记录进度回调。
final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [IngestProgress] = []

    func add(_ item: IngestProgress) { lock.withLock { items.append(item) } }
    var last: IngestProgress? { lock.withLock { items.last } }
}
