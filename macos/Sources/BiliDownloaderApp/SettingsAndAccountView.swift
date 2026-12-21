import AppKit
import SwiftUI

struct SettingsAndAccountView: View {
    @EnvironmentObject var vm: AppViewModel

    private let supportedBrowsers = ["chrome", "safari", "arc", "edge", "firefox", "brave"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("账号与软件设置")
                    .font(.system(size: 22, weight: .bold))

                accountCard
                cookieStrategyCard
                downloadPreferencesCard
                environmentDoctorCard
            }
            .padding(24)
        }
    }

    // MARK: - Bilibili Account Card

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("B 站账号登录（解锁 1080P60 / 4K 画质与规避 HTTP 412 风控）", systemImage: "person.badge.key.fill")
                .font(.system(size: 14.5, weight: .bold))

            if vm.accountStatus.isLogin {
                HStack(spacing: 14) {
                    AsyncImage(url: URL(string: vm.accountStatus.face)) { phase in
                        if let img = phase.image {
                            img.resizable().aspectRatio(contentMode: .fill)
                        } else {
                            Circle().fill(MainWindowView.biliPink.opacity(0.2))
                        }
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(vm.accountStatus.uname)
                                .font(.system(size: 15, weight: .bold))
                            if !vm.accountStatus.vipLabel.isEmpty {
                                Text(vm.accountStatus.vipLabel)
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(MainWindowView.biliPink, in: Capsule())
                            }
                        }
                        Text("UID: \(vm.accountStatus.mid) · 登录凭据已加密权限 (0600) 保存在本地 Application Support")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("刷新状态") {
                        Task { await vm.refreshEnvironmentAndAccount() }
                    }

                    Button("退出登录", role: .destructive) {
                        vm.logoutAccount()
                    }
                }
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("当前未登录 B 站账号")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("未登录状态下部分视频最高仅返回 480P/720P 或可能遇到 412 拦截。推荐使用手机 B 站 App 扫码授权，无需配置浏览器全盘访问权限。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        vm.startQRLoginFlow()
                    } label: {
                        Label("手机 B 站扫码登录", systemImage: "qrcode.viewfinder")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MainWindowView.biliPink)
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    // MARK: - Cookie Strategy Card

    private var cookieStrategyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("下载身份凭据策略 (Cookie 来源)", systemImage: "shield.lefthalf.filled")
                .font(.system(size: 14.5, weight: .bold))

            Picker("Cookie 来源", selection: $vm.cookieSourceRaw) {
                ForEach(CookieSourceOption.allCases) { opt in
                    Text(opt.label).tag(opt.rawValue)
                }
            }
            .frame(maxWidth: 460)

            if vm.cookieSource == .browser {
                HStack(spacing: 12) {
                    Picker("目标浏览器", selection: $vm.browserCookieName) {
                        ForEach(supportedBrowsers, id: \.self) { b in
                            Text(b.capitalized).tag(b)
                        }
                    }
                    .frame(width: 240)
                    Text("提示：读取 Safari Cookie 可能需要为应用开启 macOS「完全磁盘访问权限」。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            } else if vm.cookieSource == .customFile {
                HStack(spacing: 10) {
                    TextField("cookies.txt 路径…", text: $vm.customCookieFilePath)
                        .textFieldStyle(.roundedBorder)
                    Button("选择文件…") {
                        vm.chooseCustomCookieFile()
                    }
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    // MARK: - Download Preferences Card

    private var downloadPreferencesCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("存储路径与体验偏好", systemImage: "slider.horizontal.3")
                .font(.system(size: 14.5, weight: .bold))

            HStack(spacing: 10) {
                Text("默认保存根目录：")
                    .font(.system(size: 13))
                Text(vm.defaultOutputDirectory)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("选择文件夹…") {
                    vm.chooseOutputDirectory()
                }
                .controlSize(.small)
            }

            Toggle("按导出类别自动归档到子目录（Video / Audio / Danmaku / Covers…）", isOn: $vm.organizeByCategorySubfolder)
            Toggle("激活窗口时自动检测剪贴板中的 B 站链接", isOn: $vm.autoDetectClipboard)
            Toggle("下载完成时播放 macOS 提示音", isOn: $vm.playSoundOnComplete)

            HStack {
                Stepper("最大同时下载任务数：\(vm.maxConcurrentTasks)", value: $vm.maxConcurrentTasks, in: 1...4)
                    .onChange(of: vm.maxConcurrentTasks) { _, _ in
                        vm.pumpQueue()
                    }
                Spacer()
            }
        }
        .font(.system(size: 13))
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    // MARK: - Doctor Diagnostics Card

    private var environmentDoctorCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("运行环境与组件自检 (Doctor)", systemImage: "stethoscope")
                    .font(.system(size: 14.5, weight: .bold))
                Spacer()
                Button {
                    Task { await vm.refreshEnvironmentAndAccount() }
                } label: {
                    HStack(spacing: 5) {
                        if vm.isCheckingDoctor {
                            ProgressView().controlSize(.small)
                        }
                        Text("重新检测")
                    }
                }
                .controlSize(.small)
            }

            if let doc = vm.doctorReport {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        Text("核心引擎版本").foregroundStyle(.secondary)
                        Text("BiliDownloader Engine v\(doc.appVersion) (Python \(doc.pythonVersion) · \(doc.arch))")
                            .font(.system(size: 12, design: .monospaced))
                    }
                    GridRow {
                        Text("yt-dlp 组件").foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            Image(systemName: doc.ytDlpInstalled ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(doc.ytDlpInstalled ? .green : .red)
                            Text(doc.ytDlpVersion ?? "未安装")
                                .font(.system(size: 12, design: .monospaced))
                        }
                    }
                    GridRow {
                        Text("FFmpeg 音视频引擎").foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            Image(systemName: doc.ffmpegInstalled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(doc.ffmpegInstalled ? .green : .orange)
                            Text(doc.ffmpegPath ?? "未检测到 (请运行 `brew install ffmpeg` 以启用高画质音视频合并与音频转码)")
                                .font(.system(size: 12, design: .monospaced))
                        }
                    }
                }
                .font(.system(size: 12.5))

                if !doc.ffmpegInstalled {
                    HStack {
                        Text("缺少 FFmpeg 时无法合并 1080P/4K DASH 音视频流或转码 MP3/FLAC。可通过 Homebrew 一键安装：")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("复制安装命令") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("brew install ffmpeg", forType: .string)
                            vm.showToast("已复制 `brew install ffmpeg`")
                        }
                        .controlSize(.small)
                    }
                }
            } else {
                Text("正在读取组件状态…")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
}

// MARK: - QR Code Login Modal Sheet

struct QRCodeLoginSheet: View {
    @EnvironmentObject var vm: AppViewModel

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Label("手机哔哩哔哩扫码登录", systemImage: "qrcode.viewfinder")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button {
                    vm.stopQRLoginFlow()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white)
                    .frame(width: 236, height: 236)
                    .shadow(color: .black.opacity(0.08), radius: 8)

                if let img = vm.qrCodeImage {
                    Image(nsImage: img)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 204, height: 204)
                        .opacity(vm.qrLoginIsExpired ? 0.22 : 1.0)
                } else {
                    ProgressView()
                }

                if vm.qrLoginIsExpired {
                    Button("点击刷新二维码") {
                        vm.beginNewQRSession()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MainWindowView.biliPink)
                }
            }

            Text(vm.qrLoginStateText)
                .font(.system(size: 13, weight: .medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)

            Text("登录凭据仅保存在您本机 `~/Library/Application Support/BiliDownloader/cookies.txt`，绝不上传任何第三方服务器。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)

            HStack {
                Button("刷新二维码") {
                    vm.beginNewQRSession()
                }
                Button("关闭") {
                    vm.stopQRLoginFlow()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(26)
        .frame(width: 390)
    }
}
