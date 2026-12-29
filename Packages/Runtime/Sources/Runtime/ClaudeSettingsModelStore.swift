import Contracts
import Foundation

/// 读写 Claude Code 用户设置文件里的 `model`。
public struct ClaudeSettingsModelStore: DefaultModelStore {
    /// 可选项。
    public let options: [DefaultModelOption]
    private let settingsFile: URL
    private let catalog: any ModelCatalog

    /// 创建；`settingsFile` 通常是 `~/.claude/settings.json`。
    public init(settingsFile: URL, catalog: any ModelCatalog) {
        self.settingsFile = settingsFile
        self.catalog = catalog
        options = DefaultModelOptions.build(catalog)
    }

    /// 读取当前设置；文件不存在视为没有设置。
    public func current() throws -> DefaultModelState {
        guard let data = try SettingsFile.read(settingsFile) else {
            return DefaultModelState(value: nil, resolvedModelID: nil)
        }
        let value = try SettingsFile.parse(data)[ModelSettingEditor.key] as? String
        return DefaultModelState(value: value, resolvedModelID: value.flatMap(resolve))
    }

    /// 修改默认模型；nil 表示删除该设置。文件里的其他内容逐字节不变。
    public func setDefault(_ value: String?) throws {
        guard let data = try SettingsFile.read(settingsFile) else {
            if let value {
                try SettingsFile.write(ModelSettingEditor.newDocument(value), to: settingsFile)
            }
            return
        }
        let original = try SettingsFile.parse(data)
        let updated = try ModelSettingEditor.apply(value, to: data)
        try ModelSettingEditor.verify(updated, original: original, value: value)
        if updated != data {
            try SettingsFile.write(updated, to: settingsFile)
        }
    }

    private func resolve(_ value: String) -> String? {
        let name = value.trimmingCharacters(in: .whitespaces).lowercased()
            .replacingOccurrences(of: #"\[[^\]]*\]$"#, with: "", options: .regularExpression)
        switch name {
        case "opusplan", "":
            return nil
        case "best", "default":
            return latest(.opus)
        default:
            if let family = ModelFamily(rawValue: name), family != .other {
                return latest(family)
            }
            let id = ModelID.canonical(value)
            return ModelID.family(id) == .other ? nil : id
        }
    }

    private func latest(_ family: ModelFamily) -> String? {
        catalog.models.first { $0.family == family }?.id
    }
}
