import Contracts
import DesignKit
import SwiftUI

/// 读取本机记录的进度和错误，只在需要时出现。额度读取失败显示在各家的卡片里。
struct Banners: View {
    let ingest: IngestPhase

    var body: some View {
        switch ingest {
        case .indexing(let progress): IndexingBanner(progress: progress)
        case .failed(let error): ErrorBanner(error: error)
        case .idle, .ready: EmptyView()
        }
    }
}

/// 错误提示：标题和解决办法。
struct ErrorBanner: View {
    let error: UserFacingError

    var body: some View {
        Card {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Palette.line(for: .critical)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(error.title).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                    Text(error.suggestion).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }
}

/// 首次读取本机记录的进度。
struct IndexingBanner: View {
    let progress: IngestProgress

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("正在读取本机记录 \(Fmt.percent(progress.fraction * 100))，首次大约需要 1 分钟")
                    .font(.system(size: 12)).foregroundStyle(Palette.textPrimary)
                ProgressView(value: progress.fraction).progressViewStyle(.linear).controlSize(.small)
                    .accessibilityLabel("读取进度")
            }
        }
    }
}
