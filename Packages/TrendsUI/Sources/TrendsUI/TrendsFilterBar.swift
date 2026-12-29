import Contracts
import DesignKit
import SwiftUI

/// 全页共用的筛选：时间范围和度量一行，哪一家一行；选定一家后再选模型。
struct TrendsFilterBar: View {
    private static let spacing: CGFloat = 10

    let state: TrendsState
    let actions: TrendsActions
    @Binding var metric: UsageMetric

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            pickers
            if state.offersVendors { vendorChips }
            if !state.showsVendors { modelChips }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pickers: some View {
        FlowLayout(spacing: Self.spacing) {
            Picker("时间范围", selection: rangeBinding) {
                ForEach(UsageRange.allCases) { Text($0.title).tag($0) }
            }
            .segmentedStyle()
            Picker("度量", selection: $metric) {
                ForEach(UsageMetric.allCases) { Text($0.title).tag($0) }
            }
            .segmentedStyle()
        }
    }

    private var vendorChips: some View {
        FlowLayout(spacing: Self.spacing) {
            FilterChip(title: "全部", swatch: nil, isSelected: state.query.vendor == nil) { select(vendor: nil) }
            ForEach(state.vendors) { vendor in
                FilterChip(
                    title: vendor.title, swatch: Palette.color(for: vendor), isSelected: state.query.vendor == vendor
                ) { select(vendor: vendor) }
            }
        }
    }

    private var modelChips: some View {
        FlowLayout(spacing: Self.spacing) {
            FilterChip(title: "全部模型", swatch: nil, isSelected: state.query.models == nil) { select(models: nil) }
            ForEach(models) { model in
                FilterChip(
                    title: model.displayName, swatch: Palette.color(for: model),
                    isSelected: state.query.models?.contains(model.id) == true
                ) {
                    let ids = models.map(\.id)
                    select(models: ModelFilter.toggle(model.id, selected: state.query.models, available: ids))
                }
            }
        }
    }

    /// 当前这一家用过的模型。
    private var models: [ModelInfo] {
        state.availableModels.filter { state.query.vendor == nil || ModelID.vendor($0.id) == state.query.vendor }
            .sorted { ($0.family.order, $0.generation, $0.id) < ($1.family.order, $1.generation, $1.id) }
    }

    private var rangeBinding: Binding<UsageRange> {
        Binding(
            get: { state.query.range },
            set: {
                actions.setQuery(TrendsQuery(range: $0, vendor: state.query.vendor, models: state.query.models))
            })
    }

    private func select(vendor: AIVendor?) {
        actions.setQuery(TrendsQuery(range: state.query.range, vendor: vendor))
    }

    private func select(models: Set<String>?) {
        actions.setQuery(TrendsQuery(range: state.query.range, vendor: state.query.vendor, models: models))
    }
}

extension View {
    /// 分段控件的统一样式。
    func segmentedStyle() -> some View { pickerStyle(.segmented).labelsHidden().fixedSize() }
}

/// 筛选标签。
private struct FilterChip: View {
    private static let height: CGFloat = 24
    private static let radius: CGFloat = 7
    private static let swatchSize: CGFloat = 9

    let title: String
    let swatch: Color?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let swatch {
                    RoundedRectangle(cornerRadius: 2.5).fill(swatch)
                        .frame(width: Self.swatchSize, height: Self.swatchSize)
                }
                Text(title).font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(Palette.textPrimary)
            }
            .padding(.horizontal, 9)
            .frame(height: Self.height)
            .background(isSelected ? Palette.fill : Color.clear, in: shape)
            .overlay(shape.strokeBorder(isSelected ? Palette.textSecondary : Palette.border, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.radius, style: .continuous) }
}
