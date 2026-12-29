import Contracts
import DesignKit
import SwiftUI

/// 菜单栏显示的内容。
enum MenuBarStyle: String, CaseIterable, Identifiable {
    case remaining, percentAndRunning, percent, icon

    var id: String { rawValue }
    var title: String {
        switch self {
        case .remaining: "剩余额度和重置倒计时"
        case .percentAndRunning: "已用百分比和运行数量"
        case .percent: "只显示已用百分比"
        case .icon: "只显示图标"
        }
    }
}

/// 费用用哪种货币显示。
enum Currency: String, CaseIterable, Identifiable {
    case cny, usd

    var id: String { rawValue }
    var title: String {
        switch self {
        case .cny: "人民币"
        case .usd: "美元"
        }
    }
}

/// 用户设置，保存在系统偏好里。
@MainActor
final class AppSettings: ObservableObject {
    static let intervals = [3, 5, 10, 15, 30]
    static let exhausted = 100
    /// 1 美元折合多少人民币。
    static let defaultRate = 6.66
    static let thresholdChoices = [50, 75, 90, 95, exhausted]

    @AppStorage("quotaIntervalMinutes") var quotaIntervalMinutes = 5
    @AppStorage("menuBarStyle") var menuBarStyle = MenuBarStyle.remaining
    /// 菜单栏显示哪个窗口；空字符串表示自动选最紧张的。
    @AppStorage("menuBarWindowID") var menuBarWindowID = ""
    @AppStorage("alertsEnabled") var alertsEnabled = true
    @AppStorage("alertThresholds") private var rawThresholds = "75,90,100"
    @AppStorage("alertsForecast") var alertsForecast = true
    /// 每周额度快重置却还剩很多。
    @AppStorage("alertsLeftover") var alertsLeftover = true
    @AppStorage("alertsReset") var alertsReset = false
    @AppStorage("opensWindowAtLaunch") var opensWindowAtLaunch = true
    @AppStorage("currency") var currency = Currency.cny
    @AppStorage("cnyPerUSD") var cnyPerUSD = defaultRate
    /// 用户指定的 claude、codex 和 agy 命令；空字符串表示自动查找。
    @AppStorage("claudeExecutable") private var claudeExecutable = ""
    @AppStorage("codexExecutable") private var codexExecutable = ""
    @AppStorage("agyExecutable") private var agyExecutable = ""

    var thresholds: Set<Int> {
        get { Set(rawThresholds.split(separator: ",").compactMap { Int($0) }) }
        set { rawThresholds = newValue.sorted().map(String.init).joined(separator: ",") }
    }

    /// 金额的显示方式；汇率填错时用默认值。
    var money: MoneyStyle {
        switch currency {
        case .usd: .usd
        case .cny: .cny(rate: cnyPerUSD > 0 ? cnyPerUSD : Self.defaultRate)
        }
    }

    /// 用户指定的命令位置；nil 表示自动查找。
    func customExecutable(for vendor: AIVendor) -> URL? {
        let path =
            switch vendor {
            case .claude: claudeExecutable
            case .gpt: codexExecutable
            case .gemini: agyExecutable
            case .deepseek, .local: ""
            }
        return path.isEmpty ? nil : URL(filePath: path)
    }

    /// 指定一家的命令位置；nil 表示恢复自动查找。
    func setCustomExecutable(_ url: URL?, for vendor: AIVendor) {
        let path = url?.path ?? ""
        switch vendor {
        case .claude: claudeExecutable = path
        case .gpt: codexExecutable = path
        case .gemini: agyExecutable = path
        case .deepseek, .local: break
        }
    }
}

/// 记录已经发过的提醒，避免重复打扰。
@MainActor
struct SentAlerts {
    private static let key = "sentAlertIDs"
    private static let limit = 200

    /// nil 表示不记录。
    let defaults: UserDefaults?

    var ids: Set<String> { Set(defaults?.stringArray(forKey: Self.key) ?? []) }

    func add(_ newIDs: [String]) {
        guard let defaults, !newIDs.isEmpty else { return }
        let all = (defaults.stringArray(forKey: Self.key) ?? []) + newIDs
        defaults.set(Array(all.suffix(Self.limit)), forKey: Self.key)
    }
}
