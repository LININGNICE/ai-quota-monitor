import Contracts
import Foundation
import Testing

@testable import Runtime

private func store(_ file: URL) -> ClaudeSettingsModelStore {
    ClaudeSettingsModelStore(settingsFile: file, catalog: OfficialModelCatalog(claudeConfigFile: nil))
}

/// 原文、写入值、期望结果。
private let edits: [(String, String?, String)] = [
    ("{\n  \"model\": \"opus\",\n  \"a\": 1\n}\n", "sonnet", "{\n  \"model\": \"sonnet\",\n  \"a\": 1\n}\n"),
    ("{\n    \"a\": 1\n}", "opus", "{\n    \"model\": \"opus\",\n    \"a\": 1\n}"),
    ("{\"a\":1}", "opus", "{\"model\":\"opus\",\"a\":1}"),
    ("{\"a\": 1}", "opus", "{\"model\": \"opus\", \"a\": 1}"),
    ("{ \"a\": 1 }", "opus", "{ \"model\": \"opus\", \"a\": 1 }"),
    ("{}", "opus", "{\"model\": \"opus\"}"),
    ("{\n}\n", "opus", "{\n  \"model\": \"opus\"\n}\n"),
    (
        "{\"env\":{\"model\":\"x\"},\"s\":\"\\\"model\\\": }\",\"model\":\"a\\\"b\",\"l\":[\"model\",{}]}", "opus",
        "{\"env\":{\"model\":\"x\"},\"s\":\"\\\"model\\\": }\",\"model\":\"opus\",\"l\":[\"model\",{}]}"
    ),
    ("{\"env\": {\"model\": 1}}", "opus", "{\"model\": \"opus\", \"env\": {\"model\": 1}}"),
    ("{\"\\u006dodel\": null, \"b\": true}", "opus", "{\"\\u006dodel\": \"opus\", \"b\": true}"),
    ("{\n  \"model\": \"x\",\n  \"a\": 1,\n  \"b\": 2\n}", nil, "{\n  \"a\": 1,\n  \"b\": 2\n}"),
    ("{\n  \"a\": 1,\n  \"model\": \"x\",\n  \"b\": 2\n}", nil, "{\n  \"a\": 1,\n  \"b\": 2\n}"),
    ("{\n  \"a\": 1,\n  \"b\": 2,\n  \"model\": \"x\"\n}", nil, "{\n  \"a\": 1,\n  \"b\": 2\n}"),
    ("{\n  \"model\": \"x\"\n}\n", nil, "{}\n"),
    ("{\"a\":{\"model\":1}}", nil, "{\"a\":{\"model\":1}}"),
]

@Test(arguments: edits.indices)
func editsOnlyModel(_ index: Int) throws {
    let (before, value, after) = edits[index]
    let temp = try TempDirectory()
    let file = try temp.write("settings.json", before)
    try store(file).setDefault(value)
    #expect(try String(contentsOf: file, encoding: .utf8) == after)
}

@Test(arguments: ["", "{", "[1]", "{\"a\":1,}", "{'a':1}", "// c\n{}"])
func invalidFileIsNeverOverwritten(_ text: String) throws {
    let temp = try TempDirectory()
    let file = try temp.write("settings.json", text)
    #expect(throws: UserFacingError.self) { try store(file).setDefault("opus") }
    #expect(try String(contentsOf: file, encoding: .utf8) == text)
}

@Test func keepsSymlinkAndPermissions() throws {
    let temp = try TempDirectory()
    let real = try temp.write("real/settings.json", "{\"model\": \"opus\"}")
    try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: real.path)
    let link = temp.url.appendingPathComponent("settings.json")
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "real/settings.json")
    try store(link).setDefault("haiku")
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "real/settings.json")
    #expect(try String(contentsOf: real, encoding: .utf8) == "{\"model\": \"haiku\"}")
    let mode = try FileManager.default.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int
    #expect(mode == 0o640)
    #expect(
        try FileManager.default.contentsOfDirectory(atPath: temp.url.appendingPathComponent("real").path).count == 1)
}

@Test func createsMissingFile() throws {
    let temp = try TempDirectory()
    let file = temp.url.appendingPathComponent("settings.json")
    #expect(try store(file).current() == DefaultModelState(value: nil, resolvedModelID: nil))
    try store(file).setDefault(nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    try store(file).setDefault("opus")
    let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
    #expect(try store(file).current().resolvedModelID == "claude-opus-5-6")
}

@Test(
    arguments: [
        ("sonnet", "claude-sonnet-5-6"), ("opus[1m]", "claude-opus-5-6"), ("best", "claude-opus-5-6"),
        ("default", "claude-opus-5-6"), ("claude-opus-5-5[1m]", "claude-opus-5-5"), ("opusplan", nil), ("gpt", nil),
    ] as [(String, String?)])
func resolvesCurrent(_ value: String, _ expected: String?) throws {
    let temp = try TempDirectory()
    let file = try temp.write("settings.json", "{\"model\": \"\(value)\"}")
    #expect(try store(file).current() == DefaultModelState(value: value, resolvedModelID: expected))
}

@Test func optionsCoverAliasesAndRecentVersions() {
    let options = store(URL(fileURLWithPath: "/nonexistent")).options
    #expect(options.prefix(6).map(\.value) == [nil, "opus", "sonnet", "haiku", "fable", "opusplan"])
    #expect(options.contains { $0.value == "claude-opus-5-5" && $0.detail == "固定使用 Opus 5.5，不随新版本变化" })
    #expect(!options.contains { $0.value == "claude-opus-5" })
    #expect(Set(options.map(\.id)).count == options.count)
}
