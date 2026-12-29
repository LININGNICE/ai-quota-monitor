import Contracts
import Foundation

/// Ollama 的服务日志：先是模型和 token 数，最后一行是请求本身。
struct OllamaParser: LogParser {
    private static let project = "Ollama 本机推理"
    private static let requestPrefix = "[GIN] "
    private static let endpoints = ["\"/api/chat\"", "\"/api/generate\"", "\"/v1/chat/completions\""]
    private static let modelMarkers = ["model=registry.ollama.ai/library/", "model=registry.ollama.ai/"]
    private static let timeFormat = "yyyy/MM/dd - HH:mm:ss"

    private(set) var content = ParsedContent()
    private var model = AIVendor.local.rawValue
    private var tokens = TokenCounts.zero
    private let formatter = DateFormatter()

    /// 日志里是本地时间；测试里可以指定时区。
    init(timeZone: TimeZone = .current) {
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = Self.timeFormat
    }

    mutating func consume(_ line: UnsafeRawBufferPointer) {
        let text = String(decoding: line, as: UTF8.self)
        if text.hasPrefix(Self.requestPrefix) {
            if Self.endpoints.contains(where: text.contains) { finish(text) }
        } else if let range = Self.modelMarkers.lazy.compactMap({ text.range(of: $0) }).first {
            model = ModelID.local(String(text[range.upperBound...].prefix { $0 != " " && $0 != "\"" }))
        } else if let count = Self.number(after: "cached n_tokens =", in: text) {
            tokens.cacheRead = count
        } else if text.contains("prompt eval time =") {
            tokens.input = Self.number(after: "ms /", in: text) ?? 0
        } else if text.contains("eval time =") {
            tokens.output = Self.number(after: "ms /", in: text) ?? 0
        }
    }

    private mutating func finish(_ text: String) {
        let stamp = text.dropFirst(Self.requestPrefix.count).prefix(Self.timeFormat.count)
        defer { tokens = .zero }
        guard tokens.total > 0, let date = formatter.date(from: String(stamp)) else { return }
        // 日志会改名轮换，所以用时间和用量当编号，换了文件名也不会重复。
        content.append(
            ParsedEvent(
                messageID: "ollama:\(Int(date.timeIntervalSince1970))",
                requestID: "\(tokens.input)/\(tokens.cacheRead)/\(tokens.output)",
                milliseconds: Timestamp.boundary(date), model: model, sessionID: Self.project, project: Self.project,
                agentID: "", agentType: nil, tokens: tokens, isFast: false))
    }

    private static func number(after marker: String, in text: String) -> Int? {
        guard let range = text.range(of: marker) else { return nil }
        return Int(text[range.upperBound...].drop { $0 == " " }.prefix { $0.isNumber })
    }
}
