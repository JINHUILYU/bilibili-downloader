import AppKit
import SwiftUI

@main
struct BiliDownloaderMacApp: App {
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup("BiliDownloader") {
            MainWindowView()
                .environmentObject(viewModel)
                .frame(minWidth: 940, minHeight: 640)
        }
        .defaultSize(width: 1080, height: 740)

        MenuBarExtra("BiliDownloader", systemImage: "play.tv") {
            MenuBarQuickView()
                .environmentObject(viewModel)
        }
        .menuBarExtraStyle(.menu)
    }
}
