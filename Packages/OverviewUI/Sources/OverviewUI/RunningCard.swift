import Contracts
import DesignKit
import SwiftUI

/// 正在运行的模型和任务。
struct RunningCard: View {
    let snapshot: RunningSnapshot?
    let catalog: any ModelCatalog
    let openRunning: () -> Void

    var body: some View {
        Card {
            CardHeader("Claude Code 正在运行") {
                Button("查看全部", action: openRunning).controlSize(.small)
            }
            if let snapshot {
                content(snapshot)
            } else {
                note("正在检测运行中的任务")
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func content(_ snapshot: RunningSnapshot) -> some View {
        let busy = snapshot.busy.count
        if busy == 0 {
            note("现在没有模型在工作")
        } else {
            Text(headline(models: snapshot.busyByModel.count, tasks: busy))
                .font(.system(size: 22, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                ForEach(OverviewText.busyModels(snapshot.busyByModel, catalog: catalog)) { item in
                    HStack {
                        ModelLabel(item.model)
                        Spacer(minLength: 8)
                        Text("\(item.count) 个").font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let text = RunningText.unidentified(snapshot) {
                Text(text).font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
            }
        }
        if let attention = OverviewText.attention(snapshot.agents) {
            Label(attention, systemImage: "exclamationmark.circle")
                .font(.system(size: 11.5)).foregroundStyle(Palette.textSecondary)
        }
    }

    private func headline(models: Int, tasks: Int) -> String {
        models > 0 ? "\(models) 个模型 · \(tasks) 个任务在工作" : "\(tasks) 个任务在工作"
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Palette.textSecondary)
    }
}
