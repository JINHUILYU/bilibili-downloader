import AppKit
import CoreImage.CIFilterBuiltins
import Foundation
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    // MARK: - Navigation & Global UI State
    @Published var selectedSection: NavigationSection = .parse
    @Published var toastMessage: String?
    @Published var isDropTargeted: Bool = false
    @Published var historySearchQuery: String = ""
    @Published var historyFilterMode: ExportMode? = nil

    // MARK: - Link Input & Parsed Metadata
    @Published var urlInput: String = ""
    @Published var isBatchInputMode: Bool = false
    @Published var isParsing: Bool = false
    @Published var parseError: String?
    @Published var parseErrorHint: String?
    @Published var parsedInfo: VideoInfo?
    @Published var selectedPages: Set<Int> = []
    @Published var pageSearchText: String = ""
    @Published var clipboardDetectedURL: String?
    private var lastIgnoredClipboard: String = ""

    // MARK: - Export Form State
    @Published var exportMode: ExportMode = .video
    @Published var videoQuality: VideoQualityOption = .q1080
    @Published var videoContainer: VideoContainerOption = .mp4
    @Published var videoCodec: VideoCodecOption = .h264
    @Published var audioFormat: AudioFormatOption = .mp3
    @Published var audioBitrate: AudioBitrateOption = .k320
    @Published var danmakuFormat: DanmakuFormatOption = .ass

    @Published var embedMetadata: Bool = true
    @Published var embedThumbnail: Bool = true
    @Published var sidecarDanmaku: Bool = false
    @Published var sidecarSubtitle: Bool = false
    @Published var sidecarCover: Bool = false
    @Published var sidecarMetadataArchive: Bool = false

    // MARK: - Persistent Settings
    @AppStorage("defaultOutputDirectory") var defaultOutputDirectory: String = {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
        return downloads.appendingPathComponent("BiliDownloader").path
    }()
    @AppStorage("organizeByCategorySubfolder") var organizeByCategorySubfolder: Bool = true
    @AppStorage("maxConcurrentTasks") var maxConcurrentTasks: Int = 2
    @AppStorage("autoDetectClipboard") var autoDetectClipboard: Bool = true
    @AppStorage("playSoundOnComplete") var playSoundOnComplete: Bool = true
    @AppStorage("showMenuBarExtra") var showMenuBarExtra: Bool = true

    @AppStorage("cookieSourceRaw") var cookieSourceRaw: String = CookieSourceOption.savedQR.rawValue
    @AppStorage("browserCookieName") var browserCookieName: String = "chrome"
    @AppStorage("customCookieFilePath") var customCookieFilePath: String = ""

    var cookieSource: CookieSourceOption {
        get { CookieSourceOption(rawValue: cookieSourceRaw) ?? .savedQR }
        set { cookieSourceRaw = newValue.rawValue }
    }

    // MARK: - Queue & History
    @Published var tasks: [DownloadTaskItem] = []
    @Published var history: [DownloadTaskItem] = []
    private var runningProcesses: [UUID: RunningEngineProcess] = [:]

    // MARK: - Account, QR Login & Diagnostics
    @Published var accountStatus: AccountStatus = .anonymous
    @Published var doctorReport: DoctorReport?
    @Published var isCheckingDoctor: Bool = false

    @Published var isShowingQRLoginSheet: Bool = false
    @Published var qrCodeImage: NSImage?
    @Published var qrLoginStateText: String = "正在生成登录二维码…"
    @Published var qrLoginIsExpired: Bool = false
    private var qrPollingTask: Task<Void, Never>?

    private var didBootCheck = false

    init() {
        loadHistory()
    }

    func performInitialBootIfNeeded() async {
        guard !didBootCheck else { return }
        didBootCheck = true
        await refreshEnvironmentAndAccount()
    }

    // MARK: - Computed Summaries
    var activeTaskCount: Int {
        tasks.filter { $0.status == .running || $0.status == .queued }.count
    }

    var runningTaskCount: Int {
        tasks.filter { $0.status == .running }.count
    }

    var filteredPages: [VideoPage] {
        guard let pages = parsedInfo?.pages else { return [] }
        let query = pageSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return pages }
        return pages.filter {
            $0.title.localizedCaseInsensitiveContains(query) || "p\($0.page)".localizedCaseInsensitiveContains(query)
        }
    }

    // MARK: - Environment & Account

    func refreshEnvironmentAndAccount() async {
        isCheckingDoctor = true
        defer { isCheckingDoctor = false }
        if let doc = try? await EngineBridge.runJSON(["doctor", "--json"], as: DoctorReport.self) {
            self.doctorReport = doc
        }
        if let acc = try? await EngineBridge.runJSON(["auth", "status"], as: AccountStatus.self) {
            self.accountStatus = acc
        }
    }

    // MARK: - Clipboard Detection

    func inspectClipboardIfNeeded() {
        guard autoDetectClipboard else { return }
        guard let raw = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              raw != lastIgnoredClipboard,
              raw != urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        else { return }

        let pattern = #"(https?://(?:www\.|m\.)?(?:bilibili\.com|b23\.tv|bili2233\.cn)[^\s"'<>【】\[\]]+|BV[0-9A-Za-z]{10})"#
        if let range = raw.range(of: pattern, options: .regularExpression) {
            let candidate = String(raw[range])
            if candidate != parsedInfo?.bvid && candidate != parsedInfo?.url {
                clipboardDetectedURL = raw
            }
        }
    }

    func acceptClipboardSuggestion() {
        guard let detected = clipboardDetectedURL else { return }
        urlInput = detected
        clipboardDetectedURL = nil
        isBatchInputMode = false
        Task { await parseCurrentURL() }
    }

    func dismissClipboardSuggestion() {
        if let detected = clipboardDetectedURL {
            lastIgnoredClipboard = detected
        }
        clipboardDetectedURL = nil
    }

    func pasteAndParse() {
        if let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            urlInput = text
            clipboardDetectedURL = nil
        }
        Task { await parseCurrentURL() }
    }

    // MARK: - Parsing Metadata

    func parseCurrentURL() async {
        let trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            parseError = "请先粘贴或输入 B 站视频链接、分享口令或 BV 号。"
            parseErrorHint = nil
            return
        }

        isParsing = true
        parseError = nil
        parseErrorHint = nil

        var args = ["info", trimmed, "--json"]
        args.append(contentsOf: buildAuthCLIArgs())

        do {
            let info = try await EngineBridge.runJSON(args, as: VideoInfo.self)
            self.parsedInfo = info
            self.pageSearchText = ""
            if info.pages.count > 1 {
                self.selectedPages = [info.selectedPage]
            } else {
                self.selectedPages = [1]
            }
        } catch let err as EngineBridgeError {
            self.parsedInfo = nil
            self.parseError = err.localizedDescription
            self.parseErrorHint = err.recoverySuggestion
        } catch {
            self.parsedInfo = nil
            self.parseError = error.localizedDescription
        }
        isParsing = false
    }

    // MARK: - Building & Enqueueing Tasks

    private func buildAuthCLIArgs() -> [String] {
        switch cookieSource {
        case .savedQR:
            return []
        case .browser:
            let browser = browserCookieName.trimmingCharacters(in: .whitespacesAndNewlines)
            return browser.isEmpty ? ["--no-saved-cookies"] : ["--cookies-from-browser", browser]
        case .customFile:
            let path = customCookieFilePath.trimmingCharacters(in: .whitespacesAndNewlines)
            return path.isEmpty ? ["--no-saved-cookies"] : ["--cookies", path]
        case .none:
            return ["--no-saved-cookies"]
        }
    }

    func resolvedOutputDirectory(for mode: ExportMode) -> String {
        let base = URL(fileURLWithPath: defaultOutputDirectory)
        if organizeByCategorySubfolder {
            return base.appendingPathComponent(mode.subfolderName).path
        }
        return base.path
    }

    private func compactPartsString(from pages: Set<Int>) -> String {
        let sorted = pages.sorted()
        guard !sorted.isEmpty else { return "1" }
        var parts: [String] = []
        var start = sorted[0]
        var prev = sorted[0]
        for p in sorted.dropFirst() {
            if p == prev + 1 {
                prev = p
            } else {
                parts.append(start == prev ? "\(start)" : "\(start)-\(prev)")
                start = p
                prev = p
            }
        }
        parts.append(start == prev ? "\(start)" : "\(start)-\(prev)")
        return parts.joined(separator: ",")
    }

    private func buildFormatSummary(episodeNote: String?) -> String {
        var tags: [String] = []
        if let ep = episodeNote, !ep.isEmpty {
            tags.append(ep)
        }
        switch exportMode {
        case .video:
            tags.append(videoQuality.shortTag)
            tags.append(videoContainer.label)
            if videoCodec != .auto {
                tags.append(videoCodec.rawValue.uppercased())
            }
        case .videoOnly:
            tags.append("无声画面")
            tags.append(videoQuality.shortTag)
            tags.append(videoContainer.label)
        case .audio:
            tags.append(audioFormat.rawValue.uppercased())
            if !audioFormat.isLossless {
                tags.append("\(audioBitrate.rawValue)k")
            } else {
                tags.append("无损")
            }
        case .danmaku:
            tags.append("弹幕 \(danmakuFormat.rawValue.uppercased())")
        case .cover:
            tags.append("高清封面原图")
        case .subtitle:
            tags.append("字幕 SRT")
        case .metadata:
            tags.append("Markdown + JSON")
        }

        if exportMode == .video || exportMode == .audio {
            if sidecarDanmaku && exportMode == .video { tags.append("+弹幕") }
            if sidecarSubtitle && exportMode == .video { tags.append("+字幕") }
            if sidecarCover { tags.append("+封面") }
        }
        return tags.joined(separator: " · ")
    }

    func enqueueCurrentDownload(startImmediately: Bool = true, navigateToQueue: Bool = true) {
        if isBatchInputMode {
            enqueueBatchURLs(startImmediately: startImmediately, navigateToQueue: navigateToQueue)
            return
        }

        let targetURL = (parsedInfo?.inputUrl ?? urlInput).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetURL.isEmpty else {
            showToast("请先输入有效的 B 站链接")
            return
        }

        let outDir = resolvedOutputDirectory(for: exportMode)
        var episodeNote: String? = nil
        var episodeArgs: [String] = []

        if let info = parsedInfo, info.pages.count > 1 {
            let chosen = selectedPages.isEmpty ? Set([info.selectedPage]) : selectedPages
            if chosen.count == info.pages.count {
                episodeArgs = ["--all-parts"]
                episodeNote = "全部 \(info.pages.count)P"
            } else {
                let spec = compactPartsString(from: chosen)
                episodeArgs = ["--parts", spec]
                episodeNote = "P\(spec)"
            }
        }

        let cliArgs = buildExportCLIArguments(url: targetURL, outputDir: outDir, episodeArgs: episodeArgs)
        let item = DownloadTaskItem(
            id: UUID(),
            createdAt: Date(),
            finishedAt: nil,
            url: targetURL,
            title: parsedInfo?.title ?? targetURL,
            bvid: parsedInfo?.bvid ?? "",
            coverUrl: parsedInfo?.coverUrl ?? "",
            upName: parsedInfo?.owner.name ?? "",
            mode: exportMode,
            formatSummary: buildFormatSummary(episodeNote: episodeNote),
            cliArguments: cliArgs,
            outputDirectory: outDir,
            status: startImmediately ? .queued : .cancelled,
            progress: 0.0,
            phaseText: startImmediately ? "等待开始…" : "已暂存（点击重试启动）",
            speedBytesPerSec: 0,
            etaSeconds: nil,
            outputFiles: [],
            errorMessage: nil,
            errorHint: nil
        )

        tasks.insert(item, at: 0)
        showToast("已加入下载队列：\(item.title)")
        if navigateToQueue {
            selectedSection = .queue
        }
        if startImmediately {
            pumpQueue()
        }
    }

    private func enqueueBatchURLs(startImmediately: Bool, navigateToQueue: Bool) {
        let lines = urlInput
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else {
            showToast("请每行输入一个 B 站链接或 BV 号")
            return
        }

        let outDir = resolvedOutputDirectory(for: exportMode)
        for line in lines.reversed() {
            let cliArgs = buildExportCLIArguments(url: line, outputDir: outDir, episodeArgs: [])
            let item = DownloadTaskItem(
                id: UUID(),
                createdAt: Date(),
                finishedAt: nil,
                url: line,
                title: line,
                bvid: "",
                coverUrl: "",
                upName: "",
                mode: exportMode,
                formatSummary: buildFormatSummary(episodeNote: nil),
                cliArguments: cliArgs,
                outputDirectory: outDir,
                status: startImmediately ? .queued : .cancelled,
                progress: 0,
                phaseText: "等待开始…",
                speedBytesPerSec: 0,
                etaSeconds: nil,
                outputFiles: [],
                errorMessage: nil,
                errorHint: nil
            )
            tasks.insert(item, at: 0)
        }

        showToast("已批量添加 \(lines.count) 个任务到下载队列")
        if navigateToQueue {
            selectedSection = .queue
        }
        if startImmediately {
            pumpQueue()
        }
    }

    func quickDownloadFromClipboard(mode: ExportMode) {
        guard let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            showToast("剪贴板为空")
            return
        }
        let previousMode = exportMode
        exportMode = mode
        let outDir = resolvedOutputDirectory(for: mode)
        let cliArgs = buildExportCLIArguments(url: text, outputDir: outDir, episodeArgs: [])
        let summary = buildFormatSummary(episodeNote: nil)
        exportMode = previousMode

        let item = DownloadTaskItem(
            id: UUID(),
            createdAt: Date(),
            finishedAt: nil,
            url: text,
            title: text,
            bvid: "",
            coverUrl: "",
            upName: "",
            mode: mode,
            formatSummary: summary,
            cliArguments: cliArgs,
            outputDirectory: outDir,
            status: .queued,
            progress: 0,
            phaseText: "等待开始…",
            speedBytesPerSec: 0,
            etaSeconds: nil,
            outputFiles: [],
            errorMessage: nil,
            errorHint: nil
        )
        tasks.insert(item, at: 0)
        selectedSection = .queue
        pumpQueue()
    }

    func quickSaveCurrentCover() {
        guard let info = parsedInfo else { return }
        let outDir = resolvedOutputDirectory(for: .cover)
        var args = ["export", info.url, "--mode", "cover", "--output", outDir, "--progress-json"]
        args.append(contentsOf: buildAuthCLIArgs())
        let item = DownloadTaskItem(
            id: UUID(),
            createdAt: Date(),
            finishedAt: nil,
            url: info.url,
            title: info.title,
            bvid: info.bvid,
            coverUrl: info.coverUrl,
            upName: info.owner.name,
            mode: .cover,
            formatSummary: "高清封面原图",
            cliArguments: args,
            outputDirectory: outDir,
            status: .queued,
            progress: 0,
            phaseText: "正在准备保存封面…",
            speedBytesPerSec: 0,
            etaSeconds: nil,
            outputFiles: [],
            errorMessage: nil,
            errorHint: nil
        )
        tasks.insert(item, at: 0)
        showToast("已开始保存高清封面")
        pumpQueue()
    }

    private func buildExportCLIArguments(url: String, outputDir: String, episodeArgs: [String]) -> [String] {
        var args = [
            "export",
            url,
            "--mode", exportMode.rawValue,
            "--output", outputDir,
            "--quality", videoQuality.rawValue,
            "--format", videoContainer.rawValue,
            "--codec", videoCodec.rawValue,
            "--audio-format", audioFormat.rawValue,
            "--audio-quality", audioBitrate.rawValue,
            "--danmaku-format", danmakuFormat.rawValue,
            "--progress-json",
        ]

        if exportMode == .video || exportMode == .audio || exportMode == .videoOnly {
            if embedMetadata { args.append("--embed-metadata") }
            if embedThumbnail && exportMode != .videoOnly { args.append("--embed-thumbnail") }
            if sidecarDanmaku && exportMode == .video { args.append("--danmaku") }
            if sidecarSubtitle && exportMode == .video { args.append("--subtitles") }
            if sidecarCover { args.append("--save-cover") }
            if sidecarMetadataArchive { args.append("--save-metadata") }
        }

        args.append(contentsOf: episodeArgs)
        args.append(contentsOf: buildAuthCLIArgs())
        return args
    }

    // MARK: - Queue Execution & Control

    func pumpQueue() {
        let cap = max(1, min(4, maxConcurrentTasks))
        while runningTaskCount < cap {
            guard let nextIndex = tasks.lastIndex(where: { $0.status == .queued }) else {
                break
            }
            let taskID = tasks[nextIndex].id
            tasks[nextIndex].status = .running
            tasks[nextIndex].phaseText = "正在连接 B 站媒体源…"
            tasks[nextIndex].errorMessage = nil
            tasks[nextIndex].errorHint = nil
            startTaskExecution(taskID: taskID)
        }
    }

    private func startTaskExecution(taskID: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        let cliArgs = tasks[idx].cliArguments

        Task { [weak self] in
            do {
                try await EngineBridge.runStreamingExport(
                    arguments: cliArgs,
                    onRegisterProcess: { [weak self] handle in
                        Task { @MainActor in
                            self?.runningProcesses[taskID] = handle
                        }
                    },
                    onEvent: { [weak self] event in
                        Task { @MainActor in
                            self?.applyProgressEvent(event, to: taskID)
                        }
                    }
                )
                guard let self else { return }
                self.runningProcesses.removeValue(forKey: taskID)
                if let finishIdx = self.tasks.firstIndex(where: { $0.id == taskID }) {
                    self.tasks[finishIdx].status = .completed
                    self.tasks[finishIdx].progress = 100.0
                    self.tasks[finishIdx].speedBytesPerSec = 0
                    self.tasks[finishIdx].etaSeconds = nil
                    self.tasks[finishIdx].phaseText = "导出完成"
                    self.tasks[finishIdx].finishedAt = Date()
                    self.appendToHistory(self.tasks[finishIdx])
                    if self.playSoundOnComplete {
                        NSSound(named: NSSound.Name("Glass"))?.play()
                    }
                }
            } catch EngineBridgeError.cancelled {
                guard let self else { return }
                self.runningProcesses.removeValue(forKey: taskID)
                if let i = self.tasks.firstIndex(where: { $0.id == taskID }) {
                    self.tasks[i].status = .cancelled
                    self.tasks[i].speedBytesPerSec = 0
                    self.tasks[i].etaSeconds = nil
                    self.tasks[i].phaseText = "已取消"
                }
            } catch let bridgeErr as EngineBridgeError {
                guard let self else { return }
                self.runningProcesses.removeValue(forKey: taskID)
                if let i = self.tasks.firstIndex(where: { $0.id == taskID }) {
                    self.tasks[i].status = .failed
                    self.tasks[i].speedBytesPerSec = 0
                    self.tasks[i].etaSeconds = nil
                    self.tasks[i].phaseText = "导出失败"
                    self.tasks[i].errorMessage = bridgeErr.localizedDescription
                    self.tasks[i].errorHint = bridgeErr.recoverySuggestion
                }
            } catch {
                guard let self else { return }
                self.runningProcesses.removeValue(forKey: taskID)
                if let i = self.tasks.firstIndex(where: { $0.id == taskID }) {
                    self.tasks[i].status = .failed
                    self.tasks[i].speedBytesPerSec = 0
                    self.tasks[i].etaSeconds = nil
                    self.tasks[i].phaseText = "导出失败"
                    self.tasks[i].errorMessage = error.localizedDescription
                }
            }
            self?.pumpQueue()
        }
    }

    private func applyProgressEvent(_ event: EngineProgressEvent, to taskID: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }

        if let title = event.title, !title.isEmpty, tasks[idx].title == tasks[idx].url {
            tasks[idx].title = title
        }
        if let bvid = event.bvid, !bvid.isEmpty, tasks[idx].bvid.isEmpty {
            tasks[idx].bvid = bvid
        }

        switch event.event {
        case "progress":
            if let pct = event.percent {
                tasks[idx].progress = max(tasks[idx].progress, min(99.5, pct))
            }
            if let spd = event.speed {
                tasks[idx].speedBytesPerSec = spd
            }
            tasks[idx].etaSeconds = event.eta
            switch event.phase {
            case "video_stream":
                tasks[idx].phaseText = "正在下载高清视频流…"
            case "audio_stream":
                tasks[idx].phaseText = "正在下载高音质音频流…"
            case "merging":
                tasks[idx].phaseText = "流下载完成，准备合并封装…"
                tasks[idx].speedBytesPerSec = 0
            default:
                tasks[idx].phaseText = "正在下载媒体数据…"
            }
        case "postprocess":
            tasks[idx].speedBytesPerSec = 0
            tasks[idx].etaSeconds = nil
            tasks[idx].phaseText = event.message ?? "正在调用 FFmpeg 封装与写入元数据…"
        case "stage":
            if let pct = event.percent {
                tasks[idx].progress = max(tasks[idx].progress, pct)
            }
            tasks[idx].phaseText = event.message ?? "正在处理附加文件…"
        case "complete":
            tasks[idx].progress = 100.0
            if let files = event.files, !files.isEmpty {
                tasks[idx].outputFiles = files
            }
        default:
            break
        }
    }

    func cancelTask(_ taskID: UUID) {
        if let running = runningProcesses[taskID] {
            running.cancel()
            return
        }
        if let idx = tasks.firstIndex(where: { $0.id == taskID }), tasks[idx].status == .queued {
            tasks[idx].status = .cancelled
            tasks[idx].phaseText = "已取消"
        }
    }

    func retryTask(_ taskID: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[idx].status = .queued
        tasks[idx].progress = 0
        tasks[idx].speedBytesPerSec = 0
        tasks[idx].etaSeconds = nil
        tasks[idx].errorMessage = nil
        tasks[idx].errorHint = nil
        tasks[idx].phaseText = "等待重试…"
        pumpQueue()
    }

    func startAllInactiveTasks() {
        for idx in tasks.indices where tasks[idx].status == .cancelled || tasks[idx].status == .failed {
            tasks[idx].status = .queued
            tasks[idx].progress = 0
            tasks[idx].errorMessage = nil
            tasks[idx].errorHint = nil
            tasks[idx].phaseText = "等待开始…"
        }
        pumpQueue()
    }

    func clearCompletedTasks() {
        tasks.removeAll { $0.status == .completed }
    }

    func removeTask(_ taskID: UUID) {
        cancelTask(taskID)
        tasks.removeAll { $0.id == taskID }
    }

    // MARK: - Finder & Media Playback Actions

    func revealInFinder(item: DownloadTaskItem) {
        if let file = item.primaryOutputFile, FileManager.default.fileExists(atPath: file) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file)])
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: item.outputDirectory))
        }
    }

    func openPrimaryFile(item: DownloadTaskItem) {
        if let file = item.primaryOutputFile, FileManager.default.fileExists(atPath: file) {
            NSWorkspace.shared.open(URL(fileURLWithPath: file))
        } else {
            revealInFinder(item: item)
        }
    }

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择默认导出保存文件夹"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: defaultOutputDirectory)
        if panel.runModal() == .OK, let url = panel.url {
            defaultOutputDirectory = url.path
        }
    }

    func chooseCustomCookieFile() {
        let panel = NSOpenPanel()
        panel.title = "选择 Netscape 格式 cookies.txt 文件"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            customCookieFilePath = url.path
        }
    }

    // MARK: - History Persistence

    private var historyFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("BiliDownloader", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("gui_history.json")
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyFileURL),
              let decoded = try? JSONDecoder().decode([DownloadTaskItem].self, from: data)
        else { return }
        self.history = decoded
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(Array(history.prefix(200))) {
            try? data.write(to: historyFileURL, options: .atomic)
        }
    }

    private func appendToHistory(_ item: DownloadTaskItem) {
        history.removeAll { $0.id == item.id }
        history.insert(item, at: 0)
        saveHistory()
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    func removeHistoryItem(_ id: UUID) {
        history.removeAll { $0.id == id }
        saveHistory()
    }

    // MARK: - Bilibili Native QR Code Login

    func startQRLoginFlow() {
        isShowingQRLoginSheet = true
        beginNewQRSession()
    }

    func stopQRLoginFlow() {
        qrPollingTask?.cancel()
        qrPollingTask = nil
        isShowingQRLoginSheet = false
    }

    func beginNewQRSession() {
        qrPollingTask?.cancel()
        qrCodeImage = nil
        qrLoginIsExpired = false
        qrLoginStateText = "正在向 B 站申请安全登录二维码…"

        qrPollingTask = Task {
            do {
                let session = try await EngineBridge.runJSON(["auth", "qr-generate"], as: QRCodeGenerateResponse.self)
                self.qrCodeImage = Self.makeQRCodeImage(from: session.url)
                self.qrLoginStateText = "请打开手机「哔哩哔哩 App」扫描二维码登录"

                while !Task.isCancelled {
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                    if Task.isCancelled { break }
                    let poll = try await EngineBridge.runJSON(
                        ["auth", "qr-poll", session.qrcodeKey],
                        as: QRCodePollResponse.self
                    )
                    switch poll.state {
                    case "waiting":
                        self.qrLoginStateText = "请使用手机「哔哩哔哩 App」扫码…"
                    case "scanned":
                        self.qrLoginStateText = "已扫码！请在手机端点击「确认登录」"
                    case "expired":
                        self.qrLoginIsExpired = true
                        self.qrLoginStateText = "二维码已过期，请点击下方按钮刷新"
                        return
                    case "confirmed":
                        if let acc = poll.account {
                            self.accountStatus = acc
                        } else {
                            await refreshEnvironmentAndAccount()
                        }
                        self.cookieSource = .savedQR
                        self.isShowingQRLoginSheet = false
                        self.showToast("登录成功：\(self.accountStatus.uname)")
                        return
                    default:
                        break
                    }
                }
            } catch {
                if !Task.isCancelled {
                    self.qrLoginIsExpired = true
                    self.qrLoginStateText = "二维码请求失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func logoutAccount() {
        Task {
            _ = try? await EngineBridge.runJSON(["auth", "logout"], as: [String: Bool].self)
            self.accountStatus = .anonymous
            await refreshEnvironmentAndAccount()
            showToast("已退出并清除本地保存的 B 站登录凭据")
        }
    }

    private static func makeQRCodeImage(from string: String) -> NSImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }
        let transformed = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: 220, height: 220))
    }

    // MARK: - Toast Helper

    func showToast(_ message: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            toastMessage = message
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if toastMessage == message {
                withAnimation {
                    toastMessage = nil
                }
            }
        }
    }
}
