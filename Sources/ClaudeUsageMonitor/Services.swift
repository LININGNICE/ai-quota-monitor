import Contracts
import Foundation
import Ingest
import Quota
import Runtime

/// 应用依赖的全部服务；测试时可以替换。
@MainActor
struct Services {
    var usage: any UsageRepository
    var quotaHistory: any QuotaHistoryStore
    var makeQuotaProvider: @MainActor (AIVendor) -> any QuotaProvider
    var monitor: any RunningMonitor
    var defaultModel: any DefaultModelStore
    var catalog: any ModelCatalog
    var notifier: any AlertSending

    static func live(paths: AppPaths, settings: AppSettings) throws -> Services {
        let catalog = OfficialModelCatalog(claudeConfigFile: paths.claudeConfigFile)
        return Services(
            usage: try UsageStore(
                databaseURL: paths.usageDatabase,
                sources: UsageSources(claudeProjects: paths.projects, home: paths.home), prices: catalog),
            quotaHistory: try QuotaHistoryDatabase(databaseURL: paths.quotaDatabase),
            makeQuotaProvider: { quotaProvider($0, settings: settings) },
            monitor: ClaudeRunningMonitor(claudeDirectory: paths.claudeDirectory),
            defaultModel: ClaudeSettingsModelStore(settingsFile: paths.settings, catalog: catalog),
            catalog: catalog, notifier: SystemNotifier())
    }

    private static func quotaProvider(_ vendor: AIVendor, settings: AppSettings) -> any QuotaProvider {
        let executable = CLILocator.locate(vendor, custom: settings.customExecutable(for: vendor))
        return switch vendor {
        case .gpt: CodexQuotaProvider(executable: executable)
        case .gemini: AntigravityQuotaProvider(executable: executable)
        case .claude, .deepseek, .local: ClaudeCLIQuotaProvider(executable: executable)
        }
    }
}
