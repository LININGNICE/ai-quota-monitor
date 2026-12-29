import AppKit
import Contracts
import DesignKit
import Fixtures
import FleetUI
import SwiftUI

// 用示例数据把页面渲染成图片：swift run FleetUIPreview <输出目录>
NSApplication.shared.setActivationPolicy(.prohibited)
let directory = CommandLine.arguments.dropFirst().first ?? NSTemporaryDirectory()

@MainActor
func render(_ view: some View, _ name: String, width: CGFloat, height: CGFloat) throws {
    for dark in [false, true] {
        let path = "\(directory)/\(name)-\(dark ? "dark" : "light").png"
        try Snapshot.write(view, size: CGSize(width: width, height: height), dark: dark, to: path)
    }
}

@MainActor
func models(_ state: ModelsState, _ initial: ModelsInitialView = ModelsInitialView()) -> ModelsPage {
    ModelsPage(state: state, actions: .init(), catalog: Fixtures.catalog, initial: initial)
}

@MainActor
func running(_ state: RunningState, _ initial: RunningInitialView = RunningInitialView()) -> RunningPage {
    RunningPage(state: state, actions: .init(), catalog: Fixtures.catalog, initial: initial)
}

func crowdedState() -> RunningState {
    var state = Fixtures.runningPage
    let extra = (1...30).map { index in
        RunningAgent(
            id: "x\(index)", sessionID: "s1", agentType: "general-purpose",
            title: "批量核对第 \(index) 组归类数据，并把不一致的条目整理成清单交给主会话确认处理方式",
            project: "/Users/demo/work/customs", model: "claude-sonnet-5-6", status: .busy,
            startedAt: Fixtures.now.addingTimeInterval(-600), lastActivity: Fixtures.now.addingTimeInterval(-5))
    }
    var agents = state.snapshot?.agents ?? []
    agents.insert(contentsOf: extra, at: 1)
    state.snapshot = RunningSnapshot(takenAt: Fixtures.now, agents: agents)
    return state
}

try MainActor.assumeIsolated {
    try render(models(Fixtures.models), "models", width: 1_000, height: 1_620)
    try render(models(Fixtures.models), "models-narrow", width: 748, height: 1_700)
    var broken = Fixtures.models
    broken.defaultModel = DefaultModelState(value: "claude-opus-5[1m]", resolvedModelID: "claude-opus-5")
    broken.switchPhase = .failed(UserFacingError(title: "没有改成功", suggestion: "请检查设置文件是否可写，然后再试一次。"))
    let all = ModelsInitialView(showMoreVersions: true, showUnused: true)
    broken.options += ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-4-5"].map {
        DefaultModelOption(value: $0, title: ModelID.displayName($0), detail: "固定使用这个版本", modelID: $0)
    }
    try render(models(broken, all), "models-failed", width: 1_180, height: 2_000)
    try render(models(broken, all), "models-failed-narrow", width: 760, height: 2_200)
    var empty = ModelsState()
    empty.now = Fixtures.now
    empty.options = Fixtures.models.options
    empty.switchPhase = .loading
    try render(models(empty), "models-empty", width: 900, height: 850)

    try render(running(Fixtures.runningPage), "running", width: 1_000, height: 1_200)
    try render(
        running(Fixtures.runningPage, RunningInitialView(showIdle: true)), "running-narrow", width: 760, height: 1_250)
    let hovered = TimeBucket.tenMinutes.start(of: Fixtures.now.addingTimeInterval(-6 * 3_600))
    try render(
        running(crowdedState(), RunningInitialView(hovered: hovered)), "running-crowded", width: 760, height: 1_300)
    try render(
        running(crowdedState(), RunningInitialView(showIdle: true, expandAll: true)), "running-expanded",
        width: 1_180, height: 2_400)
    var none = RunningState()
    none.now = Fixtures.now
    none.snapshot = RunningSnapshot(takenAt: Fixtures.now, agents: [])
    none.interval = Fixtures.runningPage.interval
    try render(running(none), "running-empty", width: 900, height: 700)
    none.snapshot = nil
    try render(running(none), "running-loading", width: 900, height: 450)
}
