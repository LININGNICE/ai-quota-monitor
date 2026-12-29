import DesignKit
import SwiftUI

/// 读取视图实际宽度。
extension View {
    func readWidth(into width: Binding<CGFloat>) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                width.wrappedValue = $0
            }
    }
}

/// 可展开区域的开关按钮。
struct DisclosureButton: View {
    let title: String
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .bold))
                    .frame(width: 10)
                Text(title).font(.system(size: 12))
            }
            .foregroundStyle(Palette.textSecondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? "已展开" : "已收起")
    }
}

/// 细分隔线。
struct Hairline: View {
    var body: some View { Rectangle().fill(Palette.border).frame(height: 1) }
}
