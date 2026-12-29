import Contracts

/// 读取一家的额度时可能出现的、可直接展示给用户的错误。
struct QuotaError {
    static let claude = QuotaError(vendor: .claude)
    static let gpt = QuotaError(vendor: .gpt)
    static let gemini = QuotaError(vendor: .gemini)

    let vendor: AIVendor

    private var tool: String { vendor.toolName }
    /// 在终端里检查或登录时用的命令。
    private var command: String {
        switch vendor {
        case .gpt: "codex"
        case .gemini: "agy"
        default: "claude"
        }
    }

    var notFound: UserFacingError {
        let source =
            switch vendor {
            case .gpt: "ChatGPT 桌面应用或 Codex"
            case .gemini: "Antigravity 的命令行工具 agy"
            default: tool
            }
        return UserFacingError(title: "找不到 \(tool)。", suggestion: "请先安装 \(source)，或在设置里指定它的位置。")
    }
    var notLoggedIn: UserFacingError {
        let action = vendor == .claude ? "，输入 /login 登录后再刷新" : "登录后再刷新"
        return UserFacingError(title: "\(tool) 还没有登录。", suggestion: "打开终端运行 \(command)\(action)。")
    }
    var noSubscription: UserFacingError {
        UserFacingError(title: "当前登录方式没有订阅额度。", suggestion: "使用 API 密钥时按量计费；请在 \(tool) 里用订阅账号登录。")
    }
    var timedOut: UserFacingError {
        UserFacingError(title: "读取额度超时。", suggestion: "请检查网络连接，稍后再刷新。")
    }
    var unreadable: UserFacingError {
        UserFacingError(title: "看不懂额度信息。", suggestion: "可能是 \(tool) 更新了显示格式，请把本应用和 \(tool) 都更新到最新版。")
    }
    var launchFailed: UserFacingError {
        UserFacingError(title: "无法启动 \(tool)。", suggestion: "请确认设置里指定的位置正确，或重新安装 \(tool)。")
    }
    var failed: UserFacingError {
        UserFacingError(title: "读取额度失败。", suggestion: "请检查网络连接，并在终端运行 \(command) 确认它能正常使用。")
    }
}
