import AppKit
import SwiftUI

// MARK: - Download Queue View

struct DownloadQueueView: View {
    @EnvironmentObject var vm: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Toolbar Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("下载队列")
                        .font(.system(size: 21, weight: .bold))
                    Text("进行中 \(vm.runningTaskCount) · 队列等待 \(vm.tasks.filter { $0.status == .queued }.count) · 已完成 \(vm.tasks.filter { $0.status == .completed }.count)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Button {
                    vm.startAllInactiveTasks()
                } label: {
                    Label("启动所有未完成", systemImage: "play.fill")
                }
                .disabled(!vm.tasks.contains(where: { $0.status == .cancelled || $0.status == .failed }))

                Button {
                    vm.clearCompletedTasks()
                } label: {
                    Label("清理已完成", systemImage: "checkmark.circle.badge.xmark")
                }
                .disabled(!vm.tasks.contains(where: { $0.status == .completed }))

                Button {
                    let dir = URL(fileURLWithPath: vm.defaultOutputDirectory)
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(dir)
                } label: {
                    Label("打开下载目录", systemImage: "folder")
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)

            Divider()

            if vm.tasks.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tray")
                        .font(.system(size: 42))
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text("当前下载队列为空")
                        .font(.system(size: 15, weight: .semibold))
                    Text("前往「链接解析」粘贴 B 站视频链接或拖入网址即可开始导出")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Button("去新建下载") {
                        vm.selectedSection = .parse
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MainWindowView.biliPink)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(vm.tasks) { item in
                            TaskRowCard(item: item)
                        }
                    }
                    .padding(22)
                }
            }
        }
    }
}

private struct TaskRowCard: View {
    @EnvironmentObject var vm: AppViewModel
    let item: DownloadTaskItem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 14) {
                // Mini Thumbnail or Mode Icon
                ZStack {
                    if !item.coverUrl.isEmpty, let url = URL(string: item.coverUrl) {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image {
                                image.resizable().aspectRatio(16 / 10, contentMode: .fill)
                            } else {
                                Color.secondary.opacity(0.14)
                            }
                        }
                    } else {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(MainWindowView.biliPink.opacity(0.12))
                            .overlay(
                                Image(systemName: item.mode.icon)
                                    .font(.system(size: 20))
                                    .foregroundStyle(MainWindowView.biliPink)
                            )
                    }
                }
                .frame(width: 104, height: 65)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.title)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                        Spacer()
                        statusPill
                    }

                    HStack(spacing: 8) {
                        Label(item.mode.label, systemImage: item.mode.icon)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(MainWindowView.biliPink)
                        Text(item.formatSummary)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        if !item.bvid.isEmpty {
                            Text("· \(item.bvid)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if item.status == .running || item.status == .queued {
                        ProgressView(value: item.progress, total: 100.0)
                            .tint(MainWindowView.biliPink)
                    }

                    HStack(spacing: 12) {
                        Text(item.phaseText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        if item.status == .running {
                            Text(String(format: "%.1f%%", item.progress))
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            let spd = Formatters.speed(item.speedBytesPerSec)
                            if !spd.isEmpty {
                                Text(spd)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(MainWindowView.biliBlue)
                            }
                            let eta = Formatters.eta(item.etaSeconds)
                            if !eta.isEmpty {
                                Text(eta)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()
                        actionButtons
                    }
                }
            }

            if let err = item.errorMessage, item.status == .failed {
                VStack(alignment: .leading, spacing: 3) {
                    Text(err)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                    if let hint = item.errorHint, !hint.isEmpty {
                        Text("建议：\(hint)")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.orange)
                    }
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var statusPill: some View {
        let color: Color = {
            switch item.status {
            case .running: return MainWindowView.biliBlue
            case .queued: return .secondary
            case .completed: return .green
            case .failed: return .red
            case .cancelled: return .orange
            }
        }()
        return Text(item.status.label)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(color.opacity(0.13), in: Capsule())
    }

    @ViewBuilder
    private var actionButtons: some View {
        HStack(spacing: 8) {
            switch item.status {
            case .running, .queued:
                Button("取消") {
                    vm.cancelTask(item.id)
                }
                .controlSize(.small)
            case .completed:
                Button {
                    vm.openPrimaryFile(item: item)
                } label: {
                    Label("打开/播放", systemImage: "play.circle")
                }
                .controlSize(.small)

                Button {
                    vm.revealInFinder(item: item)
                } label: {
                    Label("在 Finder 显示", systemImage: "folder")
                }
                .controlSize(.small)

                Button {
                    vm.removeTask(item.id)
                } label: {
                    Image(systemName: "trash")
                }
                .controlSize(.small)
            case .failed, .cancelled:
                Button {
                    vm.retryTask(item.id)
                } label: {
                    Label("重试", systemImage: "arrow.clockwise")
                }
                .controlSize(.small)

                Button {
                    vm.removeTask(item.id)
                } label: {
                    Image(systemName: "trash")
                }
                .controlSize(.small)
            }
        }
    }
}

// MARK: - History List View

struct HistoryListView: View {
    @EnvironmentObject var vm: AppViewModel

    private var filteredHistory: [DownloadTaskItem] {
        vm.history.filter { item in
            let modeMatch = (vm.historyFilterMode == nil) || (item.mode == vm.historyFilterMode)
            let q = vm.historySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let queryMatch = q.isEmpty
                || item.title.localizedCaseInsensitiveContains(q)
                || item.bvid.localizedCaseInsensitiveContains(q)
                || item.upName.localizedCaseInsensitiveContains(q)
            return modeMatch && queryMatch
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("导出历史记录")
                        .font(.system(size: 21, weight: .bold))
                    Text("共归档 \(vm.history.count) 条已完成记录")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Picker("类型筛选", selection: $vm.historyFilterMode) {
                    Text("全部类型").tag(ExportMode?.none)
                    ForEach(ExportMode.allCases) { m in
                        Text(m.label).tag(ExportMode?.some(m))
                    }
                }
                .frame(width: 150)

                TextField("搜索标题 / BV号 / UP主…", text: $vm.historySearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)

                Button(role: .destructive) {
                    vm.clearHistory()
                } label: {
                    Label("清空历史", systemImage: "trash")
                }
                .disabled(vm.history.isEmpty)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)

            Divider()

            if filteredHistory.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text(vm.history.isEmpty ? "暂无历史导出记录" : "没有匹配筛选条件的历史记录")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredHistory) { item in
                            HStack(spacing: 14) {
                                Image(systemName: item.mode.icon)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(MainWindowView.biliPink)
                                    .frame(width: 34, height: 34)
                                    .background(MainWindowView.biliPink.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .lineLimit(1)
                                    HStack(spacing: 8) {
                                        Text(item.formatSummary)
                                        if let finished = item.finishedAt {
                                            Text("· \(finished.formatted(date: .abbreviated, time: .shortened))")
                                        }
                                        if let file = item.primaryOutputFile {
                                            Text("· \((file as NSString).lastPathComponent)")
                                                .lineLimit(1)
                                        }
                                    }
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Button("播放/打开") {
                                    vm.openPrimaryFile(item: item)
                                }
                                .controlSize(.small)

                                Button("Finder") {
                                    vm.revealInFinder(item: item)
                                }
                                .controlSize(.small)

                                Button("重新解析") {
                                    vm.urlInput = item.url
                                    vm.isBatchInputMode = false
                                    vm.selectedSection = .parse
                                    Task { await vm.parseCurrentURL() }
                                }
                                .controlSize(.small)

                                Button {
                                    vm.removeHistoryItem(item.id)
                                } label: {
                                    Image(systemName: "xmark")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                            .padding(13)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11)
                                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                            )
                        }
                    }
                    .padding(22)
                }
            }
        }
    }
}
