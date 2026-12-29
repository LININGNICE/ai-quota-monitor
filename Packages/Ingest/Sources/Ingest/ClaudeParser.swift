import Contracts
import Foundation

/// 标题行的类型。
private struct TitleKind {
    let prefix: ByteNeedle
    let field: String
    let rank: Int

    init(type: String, field: String, rank: Int) {
        prefix = ByteNeedle(#"{"type":"\#(type)""#)
        self.field = field
        self.rank = rank
    }
}

/// Claude Code 的对话记录，只对含用量或标题的行做 JSON 解析。
struct ClaudeParser: LogParser {
    private static let prefixWindow = 1_024
    private static let modelMarker = ByteNeedle(#""message":{"model":""#)
    private static let assistantMarker = ByteNeedle(#""type":"assistant""#, anchor: ":")
    private static let typePrefix = ByteNeedle(#"{"type":""#)
    private static let titleKinds = [
        TitleKind(type: "custom-title", field: "customTitle", rank: 3),
        TitleKind(type: "ai-title", field: "aiTitle", rank: 2),
        TitleKind(type: "agent-name", field: "agentName", rank: 1),
    ]

    private let acceptsTitles: Bool
    private var canonicalModels: [String: String] = [:]
    private(set) var content = ParsedContent()

    init(acceptsTitles: Bool) {
        self.acceptsTitles = acceptsTitles
    }

    mutating func consume(_ line: UnsafeRawBufferPointer) {
        if Self.typePrefix.isPrefix(of: line), let kind = Self.titleKinds.first(where: { $0.prefix.isPrefix(of: line) })
        {
            if acceptsTitles { consumeTitle(line, kind: kind) }
            return
        }
        let head = UnsafeRawBufferPointer(rebasing: line.prefix(Self.prefixWindow))
        guard Self.modelMarker.occurs(in: head) || Self.assistantMarker.occurs(in: line) else { return }
        autoreleasepool {
            guard let object = JSONLine.object(line) else { return }
            consumeAssistant(object)
        }
    }

    private mutating func consumeTitle(_ line: UnsafeRawBufferPointer, kind: TitleKind) {
        autoreleasepool {
            guard let object = JSONLine.object(line), let session = object["sessionId"] as? String,
                let title = object[kind.field] as? String, !title.isEmpty
            else { return }
            content.titles.append(ParsedTitle(sessionID: session, title: title, rank: kind.rank))
        }
    }

    private mutating func consumeAssistant(_ object: [String: Any]) {
        guard object["type"] as? String == "assistant",
            let message = object["message"] as? [String: Any],
            let messageID = message["id"] as? String,
            let rawModel = message["model"] as? String, rawModel != ModelID.synthetic,
            let usage = message["usage"] as? [String: Any],
            let stamp = object["timestamp"] as? String,
            let milliseconds = Timestamp.milliseconds(stamp)
        else { return }
        let model = canonicalModels[rawModel] ?? ModelID.canonical(rawModel)
        canonicalModels[rawModel] = model
        content.append(
            ParsedEvent(
                messageID: messageID, requestID: object["requestId"] as? String ?? "", milliseconds: milliseconds,
                model: model, sessionID: object["sessionId"] as? String ?? "",
                project: object["cwd"] as? String ?? "", agentID: object["agentId"] as? String ?? "",
                agentType: object["attributionAgent"] as? String, tokens: Self.tokens(usage),
                isFast: usage["speed"] as? String == "fast"))
    }

    private static func tokens(_ usage: [String: Any]) -> TokenCounts {
        var tokens = TokenCounts(
            input: JSONLine.count(usage, "input_tokens"), output: JSONLine.count(usage, "output_tokens"),
            cacheRead: JSONLine.count(usage, "cache_read_input_tokens"))
        if let detail = usage["cache_creation"] as? [String: Any] {
            tokens.cacheWrite5m = JSONLine.count(detail, "ephemeral_5m_input_tokens")
            tokens.cacheWrite1h = JSONLine.count(detail, "ephemeral_1h_input_tokens")
        } else {
            tokens.cacheWrite5m = JSONLine.count(usage, "cache_creation_input_tokens")
        }
        return tokens
    }
}
