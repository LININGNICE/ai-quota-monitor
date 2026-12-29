import Contracts
import DesignKit
import FleetUI
import OverviewUI
import SwiftUI
import TrendsUI

/// 主窗口：左侧导航，右侧页面。
struct MainWindow: View {
    private static let minimumSize = CGSize(width: 980, height: 620)

    @ObservedObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                ForEach(Page.allCases) { page in
                    Label(page.title, systemImage: page.symbol).badge(badge(for: page)).tag(page)
                }
            }
            .navigationSplitViewColumnWidth(min: 168, ideal: 184, max: 240)
            .safeAreaInset(edge: .bottom) { SidebarFooter() }
        } detail: {
            PageContent(model: model, page: model.page).toolbar(removing: .title)
        }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
    }

    private var selection: Binding<Page?> {
        Binding(get: { model.page }, set: { if let page = $0 { model.page = page } })
    }

    private func badge(for page: Page) -> Int { page == .running ? model.overview.running?.busy.count ?? 0 : 0 }
}

/// 按页面显示对应内容。
struct PageContent: View {
    @ObservedObject var model: AppModel
    let page: Page

    var body: some View {
        switch page {
        case .overview:
            OverviewPage(state: model.overview, actions: overviewActions, catalog: model.services.catalog)
        case .trends:
            TrendsPage(state: model.trends, actions: trendsActions, catalog: model.services.catalog)
        case .models:
            ModelsPage(state: model.models, actions: modelsActions, catalog: model.services.catalog)
        case .running:
            RunningPage(state: model.running, actions: runningActions, catalog: model.services.catalog)
        }
    }

    private var overviewActions: OverviewActions {
        OverviewActions(
            refreshQuota: { Task { await model.refreshQuota() } }, openRunning: { model.page = .running },
            openTrends: { model.page = .trends })
    }

    private var trendsActions: TrendsActions {
        TrendsActions(
            setQuery: model.setTrendsQuery, setMetric: model.setTrendsMetric, exportCSV: model.exportCSV,
            revealProject: model.revealProject)
    }

    private var modelsActions: ModelsActions {
        ModelsActions(setRange: model.setModelsRange, setDefaultModel: model.setDefaultModel)
    }

    private var runningActions: RunningActions {
        RunningActions(
            revealProject: model.revealProject,
            refresh: {
                Task {
                    await model.refreshRunning()
                    await model.loadConcurrency()
                }
            })
    }
}

private struct SidebarFooter: View {
    var body: some View {
        SettingsLink { Label("设置", systemImage: "gearshape").frame(maxWidth: .infinity, alignment: .leading) }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 18).padding(.vertical, 12)
    }
}
