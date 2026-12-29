import AppKit
import Contracts
import DesignKit
import SwiftUI

/// 程序入口：带检查参数时在命令行运行，否则启动界面。
@main
enum Entry {
    @MainActor
    static func main() {
        if let mode = CommandLineMode(arguments: CommandLine.arguments) {
            mode.run()
        } else {
            Takeover.quitOtherCopies()
            MonitorApp.main()
        }
    }
}

struct MonitorApp: App {
    static let mainWindowID = "main"
    static let name = "AI 额度监测"

    @StateObject private var settings: AppSettings
    @StateObject private var launch: Launch

    init() {
        let settings = AppSettings()
        _settings = StateObject(wrappedValue: settings)
        _launch = StateObject(wrappedValue: Launch(settings: settings))
    }

    var body: some Scene {
        Window(Self.name, id: Self.mainWindowID) {
            LaunchContent(launch: launch) { MainWindow(model: $0) }
                .environment(\.money, settings.money)
                .onAppear { NSApp.setActivationPolicy(.regular) }
                .onDisappear { NSApp.setActivationPolicy(.accessory) }
        }
        .defaultSize(width: 1_160, height: 860)
        .defaultLaunchBehavior(settings.opensWindowAtLaunch ? .presented : .suppressed)
        .commands { CommandGroup(replacing: .newItem) {} }

        MenuBarExtra {
            LaunchContent(launch: launch) { MenuBarPanel(model: $0, settings: settings) }
                .environment(\.money, settings.money)
        } label: {
            if let model = launch.model {
                MenuBarLabel(model: model, settings: settings)
            } else {
                Image(systemName: Page.overview.symbol)
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            LaunchContent(launch: launch) { SettingsView(model: $0, settings: settings, paths: launch.paths) }
        }
    }
}

/// 启动结果：成功时提供数据模型，失败时提供原因。
@MainActor
final class Launch: ObservableObject {
    let paths = AppPaths.resolve()
    @Published private(set) var model: AppModel?
    @Published private(set) var failure: UserFacingError?

    init(settings: AppSettings) {
        do {
            let model = AppModel(services: try .live(paths: paths, settings: settings), settings: settings)
            self.model = model
            model.start()
        } catch {
            failure = AppModel.describe(error, title: "没能打开应用的数据文件")
        }
    }
}

/// 启动失败时显示原因，成功时显示正常内容。
struct LaunchContent<Content: View>: View {
    @ObservedObject var launch: Launch
    @ViewBuilder let content: (AppModel) -> Content

    var body: some View {
        if let model = launch.model {
            content(model)
        } else if let failure = launch.failure {
            EmptyState(symbol: "externaldrive.badge.exclamationmark", title: failure.title, message: failure.suggestion)
                .padding().frame(minWidth: 320)
        }
    }
}
