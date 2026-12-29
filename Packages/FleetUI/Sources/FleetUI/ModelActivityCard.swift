import Contracts
import DesignKit
import SwiftUI

/// 按模型列出正在处理的任务。
struct ModelActivityCard: View {
    let activities: [ModelActivity]
    /// 列表之外的补充说明。
    var note: String?

    var body: some View {
        Card {
            CardHeader("按模型", subtitle: "每个圆点是一个正在工作的任务，悬停可看名称")
            if activities.isEmpty, note == nil {
                Text("现在没有正在工作的模型").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(activities) { ActivityRow(activity: $0) }
                }
                if let note { Text(note).font(.system(size: 12)).foregroundStyle(Palette.textSecondary) }
            }
        }
    }
}

private struct ActivityRow: View {
    let activity: ModelActivity

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ModelLabel(activity.info).frame(width: 130, alignment: .leading)
            Text("\(activity.tasks.count) 个").font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Palette.textPrimary).frame(width: 44, alignment: .trailing)
            FlowLayout(spacing: 6) {
                ForEach(activity.dots) { task in
                    Circle().fill(Palette.color(for: activity.info)).frame(width: 10, height: 10)
                        .contentShape(Circle().inset(by: -3))
                        .help(task.title)
                        .accessibilityLabel(task.title)
                }
                if activity.overflow > 0 {
                    Text("+\(activity.overflow)").font(.system(size: 11)).foregroundStyle(Palette.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
