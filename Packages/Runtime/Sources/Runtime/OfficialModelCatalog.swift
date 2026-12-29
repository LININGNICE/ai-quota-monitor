import Contracts
import Foundation

/// 几家模型的目录：内置官方价格，并用 Claude Code 在本机缓存的价格补充新模型。
public struct OfficialModelCatalog: ModelCatalog {
    /// 不单独配色的模型都用最浅的灰，在图表里合并成「其他模型」。
    private static let mergedGeneration = 2

    /// 全部已知模型，按系列顺序、由新到旧排列。
    public let models: [ModelInfo]
    private let byID: [String: ModelInfo]

    /// 创建目录；`claudeConfigFile` 通常是 `~/.claude.json`，读取失败时只用内置价格。
    public init(claudeConfigFile: URL?) {
        var prices = BuiltinPrices.table
        if let claudeConfigFile {
            CostCacheReader.merge(file: claudeConfigFile, into: &prices)
        }
        let list = Self.build(prices)
        models = list
        byID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// 返回模型价格；未知模型返回 nil。
    public func price(for modelID: String) -> ModelPrice? {
        let id = ModelID.canonical(modelID)
        return ModelID.vendor(id) == .local ? BuiltinPrices.free : byID[ModelID.official(id)]?.price
    }

    /// 查询模型；目录里没有的模型也返回可显示的信息（价格为 nil）。
    public func info(for modelID: String) -> ModelInfo {
        let id = ModelID.canonical(modelID)
        if let known = byID[id] {
            return known
        }
        let family = ModelID.family(id)
        return ModelInfo(
            id: id, displayName: ModelID.displayName(id), family: family,
            generation: generation(of: id, family: family),
            price: price(for: id))
    }

    private func generation(of id: String, family: ModelFamily) -> Int {
        guard family.isSpecific else {
            // DeepSeek 和本机模型整家只有一种颜色。
            return [.gpt, .gemini].contains(family.vendor) ? Self.mergedGeneration : 0
        }
        let version = ModelID.version(id)
        let newer = models.filter { $0.family == family }.map { ModelID.version($0.id) }
            .filter { version.lexicographicallyPrecedes($0) }
        return Set(newer).count
    }

    /// 某系列最新的模型。
    func latest(_ family: ModelFamily) -> ModelInfo? {
        models.first { $0.family == family }
    }

    private static func build(_ prices: [String: ModelPrice]) -> [ModelInfo] {
        let grouped = Dictionary(grouping: prices.keys) { ModelID.family($0) }
        return grouped.keys.sorted { $0.order < $1.order }.flatMap { family -> [ModelInfo] in
            let ids = (grouped[family] ?? []).sorted(by: isNewer)
            var versions: [[Int]] = []
            return ids.map { id in
                let version = ModelID.version(id)
                if versions.last != version {
                    versions.append(version)
                }
                return ModelInfo(
                    id: id, displayName: ModelID.displayName(id), family: family,
                    generation: versions.count - 1, price: prices[id])
            }
        }
    }

    private static func isNewer(_ lhs: String, _ rhs: String) -> Bool {
        let left = ModelID.version(lhs)
        let right = ModelID.version(rhs)
        return left == right ? lhs < rhs : right.lexicographicallyPrecedes(left)
    }
}
