import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MainWindowView: View {
    @EnvironmentObject var vm: AppViewModel

    static let biliPink = Color(red: 0.98, green: 0.44, blue: 0.60)
    static let biliBlue = Color(red: 0.14, green: 0.68, blue: 0.90)

    var body: some View {
        ZStack(alignment: .bottom) {
            NavigationSplitView {
                sidebarContent
                    .navigationSplitViewColumnWidth(min: 210, ideal: 228, max: 260)
            } detail: {
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))
            }

            if let toast = vm.toastMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(toast)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThickMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay {
            if vm.isDropTargeted {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Self.biliPink, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .background(Self.biliPink.opacity(0.08))
                    .overlay {
                        VStack(spacing: 10) {
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 38))
                                .foregroundStyle(Self.biliPink)
                            Text("松开鼠标立即解析该 B 站链接")
                                .font(.headline)
                        }
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .padding(10)
            }
        }
        .onDrop(of: [.url, .plainText], isTargeted: $vm.isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .sheet(isPresented: $vm.isShowingQRLoginSheet) {
            QRCodeLoginSheet()
                .environmentObject(vm)
        }
        .task {
            await vm.performInitialBootIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            vm.inspectClipboardIfNeeded()
        }
    }

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            // Brand Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Self.biliPink, Self.biliBlue],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 34, height: 34)
                    Image(systemName: "play.tv.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("BiliDownloader")
                        .font(.system(size: 14, weight: .bold))
                    Text("macOS 媒体导出工坊")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)

            List(NavigationSection.allCases, selection: $vm.selectedSection) { section in
                HStack(spacing: 10) {
                    Image(systemName: section.icon)
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 20)
                    Text(section.title)
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    if section == .queue && vm.activeTaskCount > 0 {
                        Text("\(vm.activeTaskCount)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Self.biliPink, in: Capsule())
                    } else if section == .history && !vm.history.isEmpty {
                        Text("\(vm.history.count)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 3)
                .tag(section)
            }
            .listStyle(.sidebar)

            Divider()

            // Bottom Account & Environment Status Card
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    if vm.accountStatus.isLogin {
                        vm.selectedSection = .settings
                    } else {
                        vm.startQRLoginFlow()
                    }
                } label: {
                    HStack(spacing: 9) {
                        Circle()
                            .fill(vm.accountStatus.isLogin ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            if vm.accountStatus.isLogin {
                                HStack(spacing: 4) {
                                    Text(vm.accountStatus.uname)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    if !vm.accountStatus.vipLabel.isEmpty {
                                        Text(vm.accountStatus.vipLabel)
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Self.biliPink, in: Capsule())
                                    }
                                }
                                Text("已解锁高码率下载权限")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("点击扫码登录 B 站")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("解锁 1080P+ / 4K 画质与防 412")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: "qrcode")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if let doc = vm.doctorReport {
                    HStack(spacing: 6) {
                        Image(systemName: doc.ffmpegInstalled ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(doc.ffmpegInstalled ? .green : .orange)
                        Text(doc.ffmpegInstalled ? "FFmpeg 与引擎就绪 (v\(doc.appVersion))" : "未检测到 FFmpeg (点击配置)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .onTapGesture {
                        vm.selectedSection = .settings
                    }
                }
            }
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch vm.selectedSection {
        case .parse:
            ParseAndExportView()
        case .queue:
            DownloadQueueView()
        case .history:
            HistoryListView()
        case .settings:
            SettingsAndAccountView()
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    Task { @MainActor in
                        vm.urlInput = url.absoluteString
                        vm.selectedSection = .parse
                        await vm.parseCurrentURL()
                    }
                } else if let url = item as? URL {
                    Task { @MainActor in
                        vm.urlInput = url.absoluteString
                        vm.selectedSection = .parse
                        await vm.parseCurrentURL()
                    }
                }
            }
            return true
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                let text: String?
                if let s = item as? String {
                    text = s
                } else if let d = item as? Data {
                    text = String(data: d, encoding: .utf8)
                } else {
                    text = nil
                }
                if let text, !text.isEmpty {
                    Task { @MainActor in
                        vm.urlInput = text
                        vm.selectedSection = .parse
                        await vm.parseCurrentURL()
                    }
                }
            }
            return true
        }
        return false
    }
}
