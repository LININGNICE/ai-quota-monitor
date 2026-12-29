import AppKit
import Contracts
import DesignKit
import Quota
import ServiceManagement
import SwiftUI

/// 设置窗口。
struct SettingsView: View {
    private static let size = CGSize(width: 520, height: 560)

    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings
    let paths: AppPaths

    var body: some View {
        TabView {
            GeneralSettings(model: model, settings: settings).tabItem { Label("通用", systemImage: "gearshape") }
            AlertSettings(settings: settings).tabItem { Label("提醒", systemImage: "bell") }
            DataSettings(settings: settings, paths: paths).tabItem { Label("数据", systemImage: "internaldrive") }
        }
        .formStyle(.grouped)
        .frame(width: Self.size.width, height: Self.size.height)
        .onAppear { NSApp.activate() }
    }
}

private struct GeneralSettings: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings
    @StateObject private var loginItem = LoginItem()

    var body: some View {
        Form {
            Section {
                Toggle("登录时自动启动", isOn: Binding(get: { loginItem.isEnabled }, set: loginItem.set))
                if let message = loginItem.message { Text(message).font(.callout).foregroundStyle(.secondary) }
                Toggle("启动时打开主窗口", isOn: $settings.opensWindowAtLaunch)
            }
            Section("菜单栏") {
                Picker("显示内容", selection: $settings.menuBarStyle) {
                    ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) }
                }
                Picker("显示哪个额度", selection: $settings.menuBarWindowID) {
                    Text("自动选最紧张的").tag("")
                    ForEach(model.overview.windows) { Text($0.fullTitle).tag($0.id) }
                }
            }
            Section("费用") {
                Picker("显示货币", selection: $settings.currency) {
                    ForEach(Currency.allCases) { Text($0.title).tag($0) }
                }
                if settings.currency == .cny {
                    TextField("1 美元等于多少人民币", value: $settings.cnyPerUSD, format: .number)
                }
            }
            Section {
                Picker("额度刷新间隔", selection: $settings.quotaIntervalMinutes) {
                    ForEach(AppSettings.intervals, id: \.self) { Text("\($0) 分钟").tag($0) }
                }
                .onChange(of: settings.quotaIntervalMinutes) { model.scheduleNextQuota() }
            } footer: {
                Text("三家分别读取，互不影响；某一家没有新用量时自动放慢到 30 分钟。查询额度不消耗额度。").foregroundStyle(.secondary)
            }
        }
    }
}

private struct AlertSettings: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section { Toggle("额度提醒", isOn: $settings.alertsEnabled) }
            Section {
                Toggle("快重置却还剩很多", isOn: $settings.alertsLeftover)
                Toggle("预计在重置前用完", isOn: $settings.alertsForecast)
                ForEach(AppSettings.thresholdChoices, id: \.self) { value in
                    Toggle(value == AppSettings.exhausted ? "额度用完" : "已用达到 \(value)%", isOn: binding(for: value))
                }
                Toggle("额度重置后", isOn: $settings.alertsReset)
            } header: {
                Text("什么时候提醒")
            } footer: {
                Text("三家都会提醒。「快重置却还剩很多」只看每家的本周总额度：重置前 24 小时和 6 小时，照现在的速度会剩 10% 以上时各提醒一次。")
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.alertsEnabled)
        }
    }

    private func binding(for value: Int) -> Binding<Bool> {
        Binding(
            get: { settings.thresholds.contains(value) },
            set: { isOn in
                if isOn { settings.thresholds.insert(value) } else { settings.thresholds.remove(value) }
            })
    }
}

private struct DataSettings: View {
    @ObservedObject var settings: AppSettings
    let paths: AppPaths

    var body: some View {
        Form {
            Section {
                ForEach(AIVendor.withQuota) { ToolRow(vendor: $0, settings: settings) }
            } header: {
                Text("读取额度用的程序")
            } footer: {
                Text("额度由这三个程序自带的功能查询，本应用不读取你的登录信息。").foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("数据文件") {
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([paths.usageDatabase]) }
                }
            } footer: {
                Text("只保存用量数字、模型、项目路径和会话标题，不保存对话内容。所有数据都留在这台电脑上。")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// 一家的命令位置，可以自己指定。
private struct ToolRow: View {
    let vendor: AIVendor
    @ObservedObject var settings: AppSettings

    var body: some View {
        let custom = settings.customExecutable(for: vendor)
        LabeledContent {
            Button("选择…", action: choose)
            if custom != nil { Button("自动查找") { settings.setCustomExecutable(nil, for: vendor) } }
        } label: {
            Text(vendor.toolName)
            Text(CLILocator.locate(vendor, custom: custom)?.path ?? "没有找到")
                .textSelection(.enabled).lineLimit(2).truncationMode(.middle)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.message = "选择 \(vendor.toolName) 的命令行程序"
        panel.showsHiddenFiles = true
        if panel.runModal() == .OK, let url = panel.url { settings.setCustomExecutable(url, for: vendor) }
    }
}

/// 登录时启动的开关。
@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    @Published private(set) var message: String?

    func set(_ enabled: Bool) {
        do {
            try enabled ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
            message =
                SMAppService.mainApp.status == .requiresApproval ? "还需要在「系统设置 > 通用 > 登录项」里允许。" : nil
        } catch {
            message = "没能修改：\(error.localizedDescription)"
        }
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}
