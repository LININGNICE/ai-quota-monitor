import Contracts
import DesignKit
import SwiftUI

/// 价目表里一家的模型。
struct PriceGroup: Identifiable, Equatable {
    var vendor: AIVendor
    var models: [ModelInfo]
    var id: String { vendor.rawValue }

    /// 按家分组；默认只列各系列最新的型号。
    static func build(_ models: [ModelInfo], includesOlder: Bool) -> [PriceGroup] {
        let shown = models.filter { $0.price != nil && (includesOlder || $0.generation == 0) }
        return Dictionary(grouping: shown) { ModelID.vendor($0.id) }.sorted { $0.key.order < $1.key.order }
            .map { PriceGroup(vendor: $0.key, models: $0.value.sorted(by: ModelOrder.precedes)) }
    }
}

/// 官方价目表：每百万 token 的价格，等价费用就是按它算的。
struct PriceTableCard: View {
    let models: [ModelInfo]
    @Environment(\.money) private var money
    @State private var includesOlder: Bool

    /// 价格的核对日期和来源，改价格时一起改。
    private static let source = "价格于 2026-12-26 从各家官网核对：Claude、OpenAI、Google AI Studio 和 DeepSeek 的价格页"
    private static let nameWidth: CGFloat = 132
    private static let numberWidth: CGFloat = 66
    private static let spacing: CGFloat = 10

    init(models: [ModelInfo], includesOlder: Bool) {
        self.models = models
        _includesOlder = State(initialValue: includesOlder)
    }

    var body: some View {
        Card {
            CardHeader("官方价目表", subtitle: "每百万 token 的价格") {
                Toggle("显示旧型号", isOn: $includesOlder).toggleStyle(.switch).controlSize(.mini)
                    .font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
            }
            VStack(spacing: 0) {
                row(name: { Text("模型") }, numbers: ["输入", "缓存读取", "缓存写入", "输出"], other: "其他情况（输入 / 输出）")
                    .font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
                ForEach(PriceGroup.build(models, includesOlder: includesOlder)) { group in
                    Hairline()
                    ForEach(group.models) { model in
                        if let price = model.price { priceRow(model, price) }
                    }
                }
            }
            Text("\(Self.source)。\(note)").font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var note: String {
        "Claude 的缓存写入是 5 分钟的价格，1 小时的是输入价的 2 倍。界面上的费用按美元价格换算。"
    }

    private func priceRow(_ model: ModelInfo, _ price: ModelPrice) -> some View {
        let base = price.base
        return row(
            name: { ModelLabel(model).help(model.id) },
            numbers: [base.input, base.cacheRead, base.cacheWrite5m, base.output].map(money.price),
            other: PriceText.others(price, vendor: ModelID.vendor(model.id), money: money)
        )
        .font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.textPrimary)
        .accessibilityElement(children: .combine)
    }

    private func row(@ViewBuilder name: () -> some View, numbers: [String], other: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Self.spacing) {
            name().frame(width: Self.nameWidth, alignment: .leading)
            ForEach(Array(numbers.enumerated()), id: \.offset) { _, text in
                Text(text).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: Self.numberWidth, alignment: .trailing)
            }
            Text(other).font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .trailing).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 6)
    }
}
