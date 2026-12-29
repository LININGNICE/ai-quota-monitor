import Contracts
import Foundation

/// Codex 的会话记录：每次请求的用量，以及当时的官方额度读数。
struct CodexParser: LogParser {
    /// 前面的行决定、后面的行要用到的信息。
    private struct Context: Codable {
        /// 所属会话；nil 表示还没读到会话信息。
        var session: String?
        /// 子 Agent 编号；主会话为空。
        var agent = ""
        var agentType: String?
        var project = ""
        var model = ""
        var isFast = false
    }

    private enum Kind: String, CaseIterable {
        case usage = "token_usage_record"
        case limits = "token_count"
        case turn = "turn_context"
        case settings = "thread_settings_applied"
        case session = "session_meta"

        var marker: ByteNeedle { ByteNeedle(#""type":"\#(rawValue)""#, anchor: "_") }
    }

    private static let markers = Kind.allCases.map { (kind: $0, needle: $0.marker) }
    /// 行的类型都写在最前面。
    private static let headLength = 512
    private static let quotaLimitID = "codex"
    private static let fastTier = "priority"
    private static let unnamedAgent = "Codex 子 Agent"
    private static let secondsPerMinute = 60.0

    private(set) var content = ParsedContent()
    private var context: Context
    private var lastReadings: [String: ParsedReading] = [:]

    /// `state` 是上次读到这里时留下的 ``state``。
    init(state: String?) {
        let data = Data((state ?? "").utf8)
        context = (try? JSONDecoder().decode(Context.self, from: data)) ?? Context()
    }

    var state: String? { (try? JSONEncoder().encode(context)).map { String(decoding: $0, as: UTF8.self) } }

    mutating func consume(_ line: UnsafeRawBufferPointer) {
        let head = UnsafeRawBufferPointer(rebasing: line.prefix(Self.headLength))
        guard let kind = Self.markers.first(where: { $0.needle.occurs(in: head) })?.kind else { return }
        autoreleasepool {
            guard let object = JSONLine.object(line), let payload = object["payload"] as? [String: Any] else { return }
            let time = (object["timestamp"] as? String).flatMap(Timestamp.milliseconds)
            switch kind {
            case .usage: if let time { consumeUsage(payload, at: time) }
            case .limits: if let time { consumeLimits(payload, at: time) }
            case .turn: apply(payload)
            case .settings: consumeSettings(payload)
            case .session: consumeSession(payload)
            }
        }
    }

    /// 从别的会话分出来的会话，会把原会话的信息也抄进来；只有第一条是自己的。
    private mutating func consumeSession(_ payload: [String: Any]) {
        guard context.session == nil, let id = payload["id"] as? String else { return }
        let session = payload["session_id"] as? String ?? id
        context.session = session
        context.project = payload["cwd"] as? String ?? ""
        guard session != id else { return }
        context.agent = id
        let source = (payload["source"] as? [String: Any])?["subagent"] as? [String: Any]
        let spawn = source?["thread_spawn"] as? [String: Any]
        context.agentType = spawn?["agent_role"] as? String ?? source?["other"] as? String ?? Self.unnamedAgent
    }

    private mutating func apply(_ settings: [String: Any]) {
        if let model = settings["model"] as? String { context.model = ModelID.canonical(model) }
        if let project = settings["cwd"] as? String { context.project = project }
    }

    private mutating func consumeSettings(_ payload: [String: Any]) {
        guard let settings = payload["thread_settings"] as? [String: Any] else { return }
        apply(settings)
        context.isFast = settings["service_tier"] as? String == Self.fastTier
    }

    private mutating func consumeUsage(_ payload: [String: Any], at time: Int64) {
        guard let id = payload["response_id"] as? String, let usage = payload["usage"] as? [String: Any] else { return }
        let cached = JSONLine.count(usage, "cached_input_tokens")
        let written = JSONLine.count(usage, "cache_write_input_tokens")
        // 官方的输入数包含缓存读写，这里要分开计价。
        let tokens = TokenCounts(
            input: max(0, JSONLine.count(usage, "input_tokens") - cached - written),
            output: JSONLine.count(usage, "output_tokens"), cacheRead: cached, cacheWrite5m: written)
        let model = (payload["model"] as? String).map(ModelID.canonical) ?? context.model
        content.append(
            ParsedEvent(
                messageID: id, requestID: "", milliseconds: time, model: model.isEmpty ? AIVendor.gpt.rawValue : model,
                sessionID: context.session ?? "", project: context.project, agentID: context.agent,
                agentType: context.agentType, tokens: tokens, isFast: context.isFast))
    }

    private mutating func consumeLimits(_ payload: [String: Any], at time: Int64) {
        guard let limits = payload["rate_limits"] as? [String: Any], limits["limit_id"] as? String == Self.quotaLimitID
        else { return }
        for key in ["primary", "secondary"] {
            guard let window = limits[key] as? [String: Any],
                let percent = (window["used_percent"] as? NSNumber)?.doubleValue,
                let minutes = (window["window_minutes"] as? NSNumber)?.doubleValue
            else { continue }
            let id = QuotaWindow.Pool.gpt.windowID(duration: minutes * Self.secondsPerMinute)
            let reading = ParsedReading(
                windowID: id, milliseconds: time, percent: percent,
                resetsAt: (window["resets_at"] as? NSNumber)?.int64Value)
            // 每次请求都带读数，只留下有变化的。
            if let last = lastReadings[id], last.percent == percent, last.resetsAt == reading.resetsAt { continue }
            lastReadings[id] = reading
            content.readings.append(reading)
        }
    }
}

/// Codex 的会话标题清单。
struct CodexTitleParser: LogParser {
    private static let rank = 1

    private(set) var content = ParsedContent()

    mutating func consume(_ line: UnsafeRawBufferPointer) {
        autoreleasepool {
            guard let object = JSONLine.object(line), let id = object["id"] as? String,
                let title = object["thread_name"] as? String, !title.isEmpty
            else { return }
            content.titles.append(ParsedTitle(sessionID: id, title: title, rank: Self.rank))
        }
    }
}
