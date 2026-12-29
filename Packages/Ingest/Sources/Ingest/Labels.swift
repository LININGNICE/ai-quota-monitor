import Foundation

/// 排行与导出共用的显示名称。
enum Labels {
    static let mainAgentID = "main"
    static let mainAgentTitle = "主对话"
    static let unknownAgentType = "未知类型"
    static let unknownProject = "未知项目"
    private static let untitledSession = "未命名会话"
    /// 桌面版给未命名会话的占位名。
    private static let placeholderTitle = "Local session"
    private static let shortIDLength = 8

    static func session(id: String, title: String?) -> String {
        if let title, !title.hasPrefix(placeholderTitle) { return title }
        return "\(untitledSession) \(id.prefix(shortIDLength))"
    }

    static func directoryName(_ path: String) -> String {
        path.isEmpty ? unknownProject : (path as NSString).lastPathComponent
    }
}

/// 请求来源：主会话或子 Agent。
struct UsageActor {
    var session: String
    var agent: String
    var project: String
    var agentType: String?

    /// Agent 类型维度的标识。
    var typeID: String { agent.isEmpty ? Labels.mainAgentID : agentType ?? Labels.unknownAgentType }
    /// Agent 类型维度的名称。
    var typeTitle: String { agent.isEmpty ? Labels.mainAgentTitle : agentType ?? Labels.unknownAgentType }
}
