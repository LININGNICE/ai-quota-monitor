import Contracts
import Foundation

/// 解析出的一次请求。
struct ParsedEvent: Sendable {
    var messageID: String
    var requestID: String
    var milliseconds: Int64
    var model: String
    var sessionID: String
    var project: String
    var agentID: String
    var agentType: String?
    var tokens: TokenCounts
    var isFast: Bool

    /// 合并同一请求的另一行：token 取大，时间取早；归属取时间更早（同时刻取编号更小）的一方。
    func merged(with other: ParsedEvent) -> ParsedEvent {
        let keepsSelf = (milliseconds, sessionID, agentID) <= (other.milliseconds, other.sessionID, other.agentID)
        var result = keepsSelf ? self : other
        result.tokens = TokenCounts(
            input: max(tokens.input, other.tokens.input), output: max(tokens.output, other.tokens.output),
            cacheRead: max(tokens.cacheRead, other.tokens.cacheRead),
            cacheWrite5m: max(tokens.cacheWrite5m, other.tokens.cacheWrite5m),
            cacheWrite1h: max(tokens.cacheWrite1h, other.tokens.cacheWrite1h))
        result.isFast = isFast || other.isFast
        return result
    }
}

/// 解析出的会话标题；`rank` 越大优先级越高。
struct ParsedTitle: Sendable {
    var sessionID: String
    var title: String
    var rank: Int
}

/// 一个请求的全局唯一键。
struct RequestKey: Hashable, Sendable {
    var messageID: String
    var requestID: String
}

/// 记录里保存的一次官方额度读数。
struct ParsedReading: Sendable, Equatable {
    var windowID: String
    var milliseconds: Int64
    var percent: Double
    /// 重置时间（秒）。
    var resetsAt: Int64?
}

/// 一个文件解析出的全部内容；同一请求的多行已经合并。
struct ParsedContent: Sendable {
    private var indexByKey: [RequestKey: Int] = [:]
    private(set) var events: [ParsedEvent] = []
    var titles: [ParsedTitle] = []
    var readings: [ParsedReading] = []

    mutating func append(_ event: ParsedEvent) {
        let key = RequestKey(messageID: event.messageID, requestID: event.requestID)
        if let index = indexByKey[key] {
            events[index] = events[index].merged(with: event)
        } else {
            indexByKey[key] = events.count
            events.append(event)
        }
    }
}

/// 逐行解析一种记录。
protocol LogParser {
    /// 目前解析出的内容。
    var content: ParsedContent { get }
    /// 下次从中间续读时需要的信息；不需要时为 nil。
    var state: String? { get }
    /// 处理一行（不含换行符）。
    mutating func consume(_ line: UnsafeRawBufferPointer)
}

extension LogParser {
    var state: String? { nil }
}

/// 解析原始字节里的 JSON。
enum JSONLine {
    static func object(_ line: UnsafeRawBufferPointer) -> [String: Any]? {
        guard let start = line.baseAddress else { return nil }
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: start), count: line.count, deallocator: .none)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func count(_ source: [String: Any], _ key: String) -> Int { (source[key] as? NSNumber)?.intValue ?? 0 }
}
