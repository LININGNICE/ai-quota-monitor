import Contracts
import Testing

@testable import Runtime

@Test func builtinPricesAndOrder() throws {
    let catalog = OfficialModelCatalog(claudeConfigFile: nil)
    #expect(catalog.models.count == 27)
    #expect(catalog.price(for: "claude-opus-5-6")?.fast?.output == 40)
    #expect(catalog.price(for: "claude-opus-4-8-20260101")?.base.cacheWrite1h == 10)
    #expect(catalog.price(for: "claude-haiku-5-5")?.longPromptThreshold == 100_000)
    #expect(catalog.price(for: "claude-nothing-1") == nil)
    #expect(catalog.models.map(\.family.order) == catalog.models.map(\.family.order).sorted())
    #expect(catalog.models.first?.id == "claude-fable-5-2")
    #expect(catalog.info(for: "claude-fable-5").generation == 2)
    #expect(catalog.info(for: "claude-opus-5").generation == 2)
    #expect(catalog.info(for: "claude-sonnet-5-6").generation == 0)
}

@Test func knowsOtherVendors() {
    let catalog = OfficialModelCatalog(claudeConfigFile: nil)
    #expect(catalog.price(for: "gpt-6.3-astra")?.base.output == 40)
    #expect(catalog.price(for: "gemini-4-neon")?.base.cacheRead == 0.15)
    #expect(catalog.price(for: "deepseek-flash")?.fast?.input == 0.30)
    #expect(catalog.price(for: "ollama:qwen3:8b")?.base.input == 0)
    #expect(catalog.price(for: "codex-auto-review") == nil)
    #expect(catalog.info(for: "gpt-6.2-astra").generation == 1)
    #expect(catalog.info(for: "gpt-7-astra").generation == 0)
    // 没有单独颜色的模型在图表里合并。
    #expect(catalog.info(for: "codex-auto-review").generation == 2)
    let borrowed = catalog.info(for: "antigravity:claude-opus-5-5")
    #expect(borrowed.family == .gemini && borrowed.generation == 2 && borrowed.price?.base.output == 20)
    #expect(borrowed.displayName == "Opus 5.5（Antigravity）")
    #expect(catalog.info(for: "deepseek-flash").generation == 0)
}

@Test func unknownModelGetsPosition() {
    let catalog = OfficialModelCatalog(claudeConfigFile: nil)
    let newer = catalog.info(for: "claude-opus-5-10")
    #expect(newer.generation == 0)
    #expect(newer.displayName == "Opus 5.10")
    #expect(newer.price == nil)
    #expect(catalog.info(for: "claude-opus-5-1").generation == 2)
    #expect(catalog.info(for: "claude-opus-4-1").generation == 7)
    #expect(catalog.info(for: "mystery").family == .other)
}

private func costs(_ input: String, extra: String = "") -> String {
    "{\"inputTokens\":\(input),\"outputTokens\":2,\"promptCacheWriteTokens\":3,"
        + "\"promptCacheWrite1hTokens\":4,\"promptCacheReadTokens\":5\(extra)}"
}

@Test func cacheOverridesAndAdds() throws {
    let temp = try TempDirectory()
    let cache = [
        "\"claude-opus-5-6\":\(costs("7"))",
        "\"claude-opus-5-7-20270101\":\(costs("9"))",
        "\"claude-haiku-5-5\":\(costs("1"))",
        "\"claude-sonnet-5\":\(costs("-1"))",
        "\"claude-sonnet-4-6\":\(costs("\"x\""))",
        "\"claude-sonnet-4-5\":\(costs("true"))",
    ].joined(separator: ",")
    let file = try temp.write(".claude.json", "{\"additionalModelCostsCache\":{\(cache)}}")
    let catalog = OfficialModelCatalog(claudeConfigFile: file)
    #expect(catalog.price(for: "claude-opus-5-6")?.base.input == 7)
    #expect(catalog.price(for: "claude-opus-5-6")?.fast?.input == 8)
    #expect(catalog.price(for: "claude-haiku-5-5")?.longPrompt?.input == 0.5)
    #expect(catalog.price(for: "claude-opus-5-7")?.base.input == 9)
    #expect(catalog.info(for: "claude-opus-5-7").generation == 0)
    #expect(catalog.info(for: "claude-opus-5-6").generation == 1)
    #expect(catalog.price(for: "claude-sonnet-5")?.base.input == 2)
    #expect(catalog.price(for: "claude-sonnet-4-6")?.base.input == 3)
    #expect(catalog.price(for: "claude-sonnet-4-5")?.base.input == 3)
}

@Test func brokenCacheFallsBack() throws {
    let temp = try TempDirectory()
    let file = try temp.write(".claude.json", "not json")
    #expect(OfficialModelCatalog(claudeConfigFile: file).models.count == 27)
    let missing = temp.url.appendingPathComponent("none")
    #expect(OfficialModelCatalog(claudeConfigFile: missing).models.count == 27)
}
