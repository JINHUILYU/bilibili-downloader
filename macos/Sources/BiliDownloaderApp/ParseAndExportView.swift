import AppKit
import SwiftUI

struct ParseAndExportView: View {
    @EnvironmentObject var vm: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerAndInputSection

                if let detected = vm.clipboardDetectedURL {
                    clipboardBanner(detected: detected)
                }

                if let err = vm.parseError {
                    errorBanner(message: err, hint: vm.parseErrorHint)
                }

                if vm.isBatchInputMode {
                    batchModeSummaryCard
                } else if let info = vm.parsedInfo {
                    videoPreviewCard(info: info)
                    if info.pages.count > 1 {
                        multiPartSelectorCard(info: info)
                    }
                } else if !vm.isParsing {
                    emptyStateFeatureGrid
                }

                exportConfigurationCard
            }
            .padding(24)
        }
    }

    // MARK: - Top Input Bar

    private var headerAndInputSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("B 站全能媒体解析与导出")
                        .font(.system(size: 22, weight: .bold))
                    Text("支持视频链接、b23.tv 短链、手机 App 分享口令、番剧 ep/ss 或直接输入 BV 号")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(isOn: $vm.isBatchInputMode) {
                    Label("批量多链接模式", systemImage: "list.bullet.rectangle")
                        .font(.system(size: 12, weight: .medium))
                }
                .toggleStyle(.button)
            }

            if vm.isBatchInputMode {
                VStack(alignment: .leading, spacing: 8) {
                    TextEditor(text: $vm.urlInput)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(height: 110)
                        .padding(6)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                        )
                    Text("每行粘贴一个 B 站视频链接、分享口令或 BV 号，配置下方导出参数后点击「批量加入下载」。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "link")
                            .foregroundStyle(.secondary)
                        TextField("粘贴 bilibili.com / b23.tv 链接、分享口令或 BV1xx411c7mD…", text: $vm.urlInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5))
                            .onSubmit {
                                Task { await vm.parseCurrentURL() }
                            }
                        if !vm.urlInput.isEmpty {
                            Button {
                                vm.urlInput = ""
                                vm.parsedInfo = nil
                                vm.parseError = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                    )

                    Button {
                        vm.pasteAndParse()
                    } label: {
                        Label("粘贴解析", systemImage: "doc.on.clipboard")
                            .font(.system(size: 13, weight: .medium))
                            .padding(.vertical, 3)
                    }
                    .controlSize(.large)

                    Button {
                        Task { await vm.parseCurrentURL() }
                    } label: {
                        HStack(spacing: 6) {
                            if vm.isParsing {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "magnifyingglass")
                            }
                            Text(vm.isParsing ? "解析中…" : "解析详情")
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MainWindowView.biliPink)
                    .controlSize(.large)
                    .disabled(vm.isParsing)
                }
            }
        }
    }

    private func clipboardBanner(detected: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(MainWindowView.biliPink)
            VStack(alignment: .leading, spacing: 2) {
                Text("检测到剪贴板中的 B 站链接")
                    .font(.system(size: 12.5, weight: .semibold))
                Text(detected)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("一键填入并解析") {
                vm.acceptClipboardSuggestion()
            }
            .buttonStyle(.borderedProminent)
            .tint(MainWindowView.biliPink)
            .controlSize(.small)

            Button {
                vm.dismissClipboardSuggestion()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(MainWindowView.biliPink.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(MainWindowView.biliPink.opacity(0.28), lineWidth: 1)
        )
    }

    private func errorBanner(message: String, hint: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.system(size: 16))
            VStack(alignment: .leading, spacing: 4) {
                Text(message)
                    .font(.system(size: 13, weight: .medium))
                if let hint, !hint.isEmpty {
                    Text(hint)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if message.contains("412") {
                Button("扫码登录") {
                    vm.startQRLoginFlow()
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.orange.opacity(0.30), lineWidth: 1)
        )
    }

    // MARK: - Rich Video Preview Card

    private func videoPreviewCard(info: VideoInfo) -> some View {
        HStack(alignment: .top, spacing: 16) {
            // Cover Thumbnail
            ZStack(alignment: .bottomTrailing) {
                AsyncImage(url: URL(string: info.coverUrl)) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(16 / 10, contentMode: .fill)
                    case .failure:
                        Rectangle()
                            .fill(Color.secondary.opacity(0.15))
                            .overlay(Image(systemName: "photo").font(.title).foregroundStyle(.secondary))
                    default:
                        Rectangle()
                            .fill(Color.secondary.opacity(0.12))
                            .overlay(ProgressView().controlSize(.small))
                    }
                }
                .frame(width: 240, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                HStack(spacing: 6) {
                    Button {
                        vm.quickSaveCurrentCover()
                    } label: {
                        Label("保存封面", systemImage: "arrow.down.to.line")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.68), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Text(info.durationText)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.72), in: Capsule())
                }
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top) {
                    Text(info.title)
                        .font(.system(size: 16, weight: .bold))
                        .lineLimit(2)
                        .textSelection(.enabled)
                    Spacer()
                    if !info.bvid.isEmpty {
                        Button {
                            if let url = URL(string: info.url) {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(info.bvid)
                                Image(systemName: "arrow.up.right.square")
                            }
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 14) {
                    Label(info.owner.name.isEmpty ? "UP主" : info.owner.name, systemImage: "person.crop.circle")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(MainWindowView.biliPink)
                    if !info.pubdateText.isEmpty {
                        Label(info.pubdateText, systemImage: "calendar")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    if info.pageCount > 1 {
                        Label("共 \(info.pageCount) 集分P", systemImage: "square.stack.3d.up")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(MainWindowView.biliBlue)
                    }
                }

                HStack(spacing: 14) {
                    statBadge(icon: "play.fill", text: Formatters.compactCount(info.stat.view))
                    statBadge(icon: "text.bubble.fill", text: Formatters.compactCount(info.stat.danmaku))
                    statBadge(icon: "hand.thumbsup.fill", text: Formatters.compactCount(info.stat.like))
                    statBadge(icon: "bitcoinsign.circle.fill", text: Formatters.compactCount(info.stat.coin))
                    statBadge(icon: "star.fill", text: Formatters.compactCount(info.stat.favorite))
                }

                if !info.description.isEmpty {
                    Text(info.description)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func statBadge(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
        }
        .foregroundStyle(.secondary)
    }

    // MARK: - Multi-Part Episode Selector

    private func multiPartSelectorCard(info: VideoInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("分P集数选择（已选 \(vm.selectedPages.count) / \(info.pages.count) 集）", systemImage: "checklist")
                    .font(.system(size: 13.5, weight: .bold))

                Spacer()

                TextField("搜索分P标题…", text: $vm.pageSearchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                    .controlSize(.small)

                Button("全选") {
                    vm.selectedPages = Set(info.pages.map(\.page))
                }
                .controlSize(.small)

                Button("反选") {
                    let all = Set(info.pages.map(\.page))
                    let inverted = all.subtracting(vm.selectedPages)
                    vm.selectedPages = inverted.isEmpty ? [info.selectedPage] : inverted
                }
                .controlSize(.small)

                Button("仅第 \(info.selectedPage) P") {
                    vm.selectedPages = [info.selectedPage]
                }
                .controlSize(.small)
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 8)], spacing: 8) {
                    ForEach(vm.filteredPages) { ep in
                        let isSelected = vm.selectedPages.contains(ep.page)
                        Button {
                            if isSelected {
                                if vm.selectedPages.count > 1 {
                                    vm.selectedPages.remove(ep.page)
                                }
                            } else {
                                vm.selectedPages.insert(ep.page)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(isSelected ? MainWindowView.biliPink : .secondary)
                                Text(String(format: "P%02d", ep.page))
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isSelected ? MainWindowView.biliPink : .secondary)
                                Text(ep.title)
                                    .font(.system(size: 12))
                                    .lineLimit(1)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(ep.durationText)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                isSelected
                                    ? MainWindowView.biliPink.opacity(0.11)
                                    : Color(nsColor: .textBackgroundColor).opacity(0.7),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(
                                        isSelected ? MainWindowView.biliPink.opacity(0.45) : Color.primary.opacity(0.08),
                                        lineWidth: 1
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 185)
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var batchModeSummaryCard: some View {
        let count = vm.urlInput
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .count
        return HStack(spacing: 12) {
            Image(systemName: "square.stack.3d.down.right.fill")
                .font(.system(size: 22))
                .foregroundStyle(MainWindowView.biliBlue)
            VStack(alignment: .leading, spacing: 2) {
                Text("已识别 \(count) 条待处理链接")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("队列调度器将按您设置的并发上限（当前 \(vm.maxConcurrentTasks) 并发）自动依次下载并导出。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(MainWindowView.biliBlue.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Empty State Feature Highlights

    private var emptyStateFeatureGrid: some View {
        HStack(spacing: 12) {
            featureChip(
                icon: "film.stack",
                color: MainWindowView.biliPink,
                title: "4K / 1080P 视频与编码优选",
                desc: "支持 MP4 / MKV / MOV 及 QuickTime 原生兼容 H.264"
            )
            featureChip(
                icon: "waveform.badge.magnifyingglass",
                color: MainWindowView.biliBlue,
                title: "FLAC 无损 / MP3 音乐导出",
                desc: "自动嵌入高清专辑封面与 UP 主艺术家标签"
            )
            featureChip(
                icon: "captions.bubble.fill",
                color: .purple,
                title: "ASS 弹幕 · 字幕 · 高清封面",
                desc: "一键转换防重叠滚动弹幕与 CC/AI 字幕 .srt"
            )
        }
    }

    private func featureChip(icon: String, color: Color, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(desc)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    // MARK: - Export Configuration Card

    private var exportConfigurationCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("导出格式与内容配置")
                .font(.system(size: 14.5, weight: .bold))

            // 7 Export Mode Pills
            HStack(spacing: 8) {
                ForEach(ExportMode.allCases) { mode in
                    let active = vm.exportMode == mode
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            vm.exportMode = mode
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: mode.icon)
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(mode.label)
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(active ? .white : .primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(
                            active
                                ? AnyShapeStyle(
                                    LinearGradient(
                                        colors: [MainWindowView.biliPink, MainWindowView.biliPink.opacity(0.85)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                : AnyShapeStyle(Color(nsColor: .textBackgroundColor)),
                            in: RoundedRectangle(cornerRadius: 9)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .strokeBorder(active ? Color.clear : Color.primary.opacity(0.11), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            // Context-specific Parameters
            Group {
                switch vm.exportMode {
                case .video, .videoOnly:
                    videoOptionsGrid
                case .audio:
                    audioOptionsGrid
                case .danmaku:
                    Picker("弹幕导出格式", selection: $vm.danmakuFormat) {
                        ForEach(DanmakuFormatOption.allCases) { opt in
                            Text(opt.label).tag(opt)
                        }
                    }
                    .frame(maxWidth: 420)
                case .cover:
                    Text("将直接下载并保存视频的高清原始封面图（JPG / PNG）。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                case .subtitle:
                    Text("将提取视频自带的 CC 字幕或 AI 字幕并转换为通用 `.srt` 外挂字幕（部分 AI 字幕需先在设置中扫码登录 B 站账号）。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                case .metadata:
                    Text("将导出包含标题、UP主、播放互动数据、简介及完整分P目录的 `.info.md` 与 `.info.json` 归档文件。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            // Output Folder & Primary Download Actions
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(MainWindowView.biliBlue)
                    Text(vm.resolvedOutputDirectory(for: vm.exportMode))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Button("更改目录…") {
                    vm.chooseOutputDirectory()
                }
                .controlSize(.small)

                Button("在 Finder 打开") {
                    let path = vm.resolvedOutputDirectory(for: vm.exportMode)
                    try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                }
                .controlSize(.small)

                Spacer()

                Button {
                    vm.enqueueCurrentDownload(startImmediately: false, navigateToQueue: false)
                } label: {
                    Label("暂存至队列", systemImage: "plus.rectangle.on.folder")
                        .padding(.vertical, 3)
                }
                .controlSize(.large)

                Button {
                    vm.enqueueCurrentDownload(startImmediately: true, navigateToQueue: true)
                } label: {
                    Label(vm.isBatchInputMode ? "批量开始下载" : "立即下载导出", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 13.5, weight: .bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                }
                .buttonStyle(.borderedProminent)
                .tint(MainWindowView.biliPink)
                .controlSize(.large)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var videoOptionsGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 18) {
                Picker("目标画质", selection: $vm.videoQuality) {
                    ForEach(VideoQualityOption.allCases) { q in
                        Text(q.label).tag(q)
                    }
                }
                .frame(maxWidth: 260)

                Picker("封装格式", selection: $vm.videoContainer) {
                    ForEach(VideoContainerOption.allCases) { c in
                        Text(c.label).tag(c)
                    }
                }
                .frame(maxWidth: 170)

                Picker("视频编码", selection: $vm.videoCodec) {
                    ForEach(VideoCodecOption.allCases) { codec in
                        Text(codec.label).tag(codec)
                    }
                }
            }

            if vm.exportMode == .video {
                HStack(spacing: 18) {
                    Toggle("内嵌封面图", isOn: $vm.embedThumbnail)
                    Toggle("写入标题/作者元数据", isOn: $vm.embedMetadata)
                    Toggle("同步导出 ASS 弹幕", isOn: $vm.sidecarDanmaku)
                    Toggle("同步提取 SRT 字幕", isOn: $vm.sidecarSubtitle)
                    Toggle("保存封面原图", isOn: $vm.sidecarCover)
                }
                .font(.system(size: 12.5))
                .toggleStyle(.checkbox)
            }
        }
    }

    private var audioOptionsGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 18) {
                Picker("音频格式", selection: $vm.audioFormat) {
                    ForEach(AudioFormatOption.allCases) { fmt in
                        Text(fmt.label).tag(fmt)
                    }
                }
                .frame(maxWidth: 280)

                Picker("目标码率", selection: $vm.audioBitrate) {
                    ForEach(AudioBitrateOption.allCases) { br in
                        Text(br.label).tag(br)
                    }
                }
                .frame(maxWidth: 200)
                .disabled(vm.audioFormat.isLossless)

                if vm.audioFormat.isLossless {
                    Text("无损格式自动保留原始音频采样精度")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 18) {
                Toggle("内嵌专辑封面图", isOn: $vm.embedThumbnail)
                Toggle("写入歌名与 UP 主艺术家标签", isOn: $vm.embedMetadata)
                Toggle("同步保存封面原图", isOn: $vm.sidecarCover)
            }
            .font(.system(size: 12.5))
            .toggleStyle(.checkbox)
        }
    }
}
