import Contracts
import Foundation

/// Antigravity 的对话步骤记录；用过模型的步骤带有 token 数。
struct AntigravityParser: LogParser {
    /// 记录里没有项目目录。
    private static let project = "Antigravity（没有记录项目）"
    private static let marker = ByteNeedle(#""input_tokens":"#, anchor: "_")
    private static let conversationFolder = "brain"

    private(set) var content = ParsedContent()
    private let conversation: String
    /// 最近一次出现的模型；个别步骤没有写模型。
    private var model: String

    /// - Parameters:
    ///   - path: 记录文件的位置，对话编号在路径里。
    ///   - state: 上次读到这里时留下的 ``state``。
    init(path: String, state: String?) {
        let parts = path.split(separator: "/")
        conversation = parts.firstIndex(of: Self.conversationFolder[...]).map { String(parts[$0 + 1]) } ?? path
        model = state ?? AIVendor.gemini.rawValue
    }

    var state: String? { model }

    mutating func consume(_ line: UnsafeRawBufferPointer) {
        guard Self.marker.occurs(in: line) else { return }
        autoreleasepool {
            guard let object = JSONLine.object(line), let step = (object["step_index"] as? NSNumber)?.intValue,
                object["input_tokens"] is NSNumber, let stamp = object["created_at"] as? String,
                let time = Timestamp.milliseconds(stamp)
            else { return }
            if let raw = object["model"] as? String, !raw.isEmpty { model = ModelID.antigravity(raw) }
            // 这里的输入数不含缓存读取。
            let tokens = TokenCounts(
                input: JSONLine.count(object, "input_tokens"), output: JSONLine.count(object, "output_tokens"),
                cacheRead: JSONLine.count(object, "cache_read_tokens"))
            content.append(
                ParsedEvent(
                    messageID: "agy:\(conversation)", requestID: String(step), milliseconds: time, model: model,
                    sessionID: conversation, project: Self.project, agentID: "", agentType: nil, tokens: tokens,
                    isFast: false))
        }
    }
}
