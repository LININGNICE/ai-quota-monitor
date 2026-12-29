import Contracts

/// 生成默认模型的可选项。
enum DefaultModelOptions {
    private static let aliases: [ModelFamily] = [.opus, .sonnet, .haiku, .fable]
    /// 列出具体版本的代数。
    private static let pinnedGenerations = 2

    /// 按目录生成可选项。
    static func build(_ catalog: any ModelCatalog) -> [DefaultModelOption] {
        var options = [
            DefaultModelOption(value: nil, title: "跟随官方默认", detail: "不指定模型，由 Claude Code 决定", modelID: nil)
        ]
        options += aliases.compactMap { family in
            catalog.models.first { $0.family == family }.map { latest in
                DefaultModelOption(
                    value: family.rawValue, title: family.title, detail: "始终使用最新的 \(family.title)",
                    modelID: latest.id)
            }
        }
        options.append(
            DefaultModelOption(
                value: "opusplan", title: "Opus 规划 + Sonnet 执行", detail: "规划时用 Opus，执行时用 Sonnet", modelID: nil))
        options += catalog.models
            .filter { $0.family.vendor == .claude && $0.family.isSpecific && $0.generation < pinnedGenerations }
            .map { model in
                DefaultModelOption(
                    value: model.id, title: model.displayName,
                    detail: "固定使用 \(model.displayName)，不随新版本变化", modelID: model.id)
            }
        return options
    }
}
