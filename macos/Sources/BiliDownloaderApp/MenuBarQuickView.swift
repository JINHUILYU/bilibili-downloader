import AppKit
import SwiftUI

struct MenuBarQuickView: View {
    @EnvironmentObject var vm: AppViewModel

    var body: some View {
        Button("用剪贴板链接立即下载视频") {
            NSApplication.shared.activate(ignoringOtherApps: true)
            vm.quickDownloadFromClipboard(mode: .video)
        }

        Button("用剪贴板链接立即提取音频") {
            NSApplication.shared.activate(ignoringOtherApps: true)
            vm.quickDownloadFromClipboard(mode: .audio)
        }

        if vm.activeTaskCount > 0 {
            Divider()
            Text("进行中任务：\(vm.activeTaskCount)")
        }

        Divider()

        Button("显示主窗口") {
            NSApplication.shared.activate(ignoringOtherApps: true)
            for window in NSApplication.shared.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }

        Button("打开下载文件夹") {
            let dir = URL(fileURLWithPath: vm.defaultOutputDirectory)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            NSWorkspace.shared.open(dir)
        }

        Divider()

        Button("退出 BiliDownloader") {
            NSApplication.shared.terminate(nil)
        }
    }
}
