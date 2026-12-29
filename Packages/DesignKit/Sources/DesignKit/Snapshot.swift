import AppKit
import SwiftUI

/// 把视图离屏渲染成 PNG，供开发时检查界面。
@MainActor
public enum Snapshot {
    private static let settleTime: TimeInterval = 0.5

    /// 渲染并写入文件。命令行程序需先设置 `NSApplication.shared.setActivationPolicy(.prohibited)`。
    public static func write(_ view: some View, size: CGSize, dark: Bool, to path: String) throws {
        let root = view.frame(width: size.width, height: size.height).environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: root)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(settleTime))
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        host.cacheDisplay(in: host.bounds, to: image)
        guard let data = image.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: URL(fileURLWithPath: path))
    }
}
