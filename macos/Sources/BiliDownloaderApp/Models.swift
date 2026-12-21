import Foundation

// MARK: - Engine API Response Models

struct VideoOwner: Codable, Equatable {
    let name: String
    let mid: Int
    let face: String
}

struct VideoStat: Codable, Equatable {
    let view: Int
    let danmaku: Int
    let reply: Int
    let favorite: Int
    let coin: Int
    let share: Int
    let like: Int
}

struct VideoPage: Codable, Equatable, Identifiable {
    let page: Int
    let cid: Int
    let title: String
    let duration: Int
    let durationText: String

    var id: Int { page }

    enum CodingKeys: String, CodingKey {
        case page, cid, title, duration
        case durationText = "duration_text"
    }
}

struct SubtitleTrackInfo: Codable, Equatable, Identifiable {
    let lan: String
    let lanDoc: String
    let subtitleUrl: String
    let aiType: Int

    var id: String { "\(lan)-\(subtitleUrl)" }

    enum CodingKeys: String, CodingKey {
        case lan
        case lanDoc = "lan_doc"
        case subtitleUrl = "subtitle_url"
        case aiType = "ai_type"
    }
}

struct VideoInfo: Codable, Equatable {
    let title: String
    let description: String
    let playCount: Int
    let danmakuCount: Int
    let bvid: String
    let aid: Int
    let cid: Int
    let url: String
    let inputUrl: String?
    let coverUrl: String
    let duration: Int
    let durationText: String
    let pubdate: Int
    let pubdateText: String
    let isBangumi: Bool
    let owner: VideoOwner
    let stat: VideoStat
    let selectedPage: Int
    let pageCount: Int
    let pages: [VideoPage]
    let subtitles: [SubtitleTrackInfo]?

    enum CodingKeys: String, CodingKey {
        case title, description, bvid, aid, cid, url, duration, pubdate, owner, stat, pages, subtitles
        case playCount = "play_count"
        case danmakuCount = "danmaku_count"
        case inputUrl = "input_url"
        case coverUrl = "cover_url"
        case durationText = "duration_text"
        case pubdateText = "pubdate_text"
        case isBangumi = "is_bangumi"
        case selectedPage = "selected_page"
        case pageCount = "page_count"
    }
}

struct AccountStatus: Codable, Equatable {
    let isLogin: Bool
    let uname: String
    let mid: Int
    let face: String
    let vipStatus: Int
    let vipLabel: String
    let cookieFile: String?

    enum CodingKeys: String, CodingKey {
        case uname, mid, face
        case isLogin = "is_login"
        case vipStatus = "vip_status"
        case vipLabel = "vip_label"
        case cookieFile = "cookie_file"
    }

    static let anonymous = AccountStatus(
        isLogin: false,
        uname: "",
        mid: 0,
        face: "",
        vipStatus: 0,
        vipLabel: "",
        cookieFile: nil
    )
}

struct QRCodeGenerateResponse: Codable {
    let url: String
    let qrcodeKey: String

    enum CodingKeys: String, CodingKey {
        case url
        case qrcodeKey = "qrcode_key"
    }
}

struct QRCodePollResponse: Codable {
    let state: String // "waiting" | "scanned" | "expired" | "confirmed"
    let statusCode: Int?
    let message: String
    let cookieFile: String?
    let account: AccountStatus?

    enum CodingKeys: String, CodingKey {
        case state, message, account
        case statusCode = "status_code"
        case cookieFile = "cookie_file"
    }
}

struct DoctorReport: Codable, Equatable {
    let appVersion: String
    let pythonVersion: String
    let platform: String
    let arch: String
    let ytDlpInstalled: Bool
    let ytDlpVersion: String?
    let ffmpegInstalled: Bool
    let ffmpegPath: String?
    let ffmpegVersion: String?
    let ffprobeInstalled: Bool
    let ffprobePath: String?
    let appSupportDir: String
    let cookieFile: String
    let hasSavedCookies: Bool

    enum CodingKeys: String, CodingKey {
        case platform, arch
        case appVersion = "app_version"
        case pythonVersion = "python_version"
        case ytDlpInstalled = "yt_dlp_installed"
        case ytDlpVersion = "yt_dlp_version"
        case ffmpegInstalled = "ffmpeg_installed"
        case ffmpegPath = "ffmpeg_path"
        case ffmpegVersion = "ffmpeg_version"
        case ffprobeInstalled = "ffprobe_installed"
        case ffprobePath = "ffprobe_path"
        case appSupportDir = "app_support_dir"
        case cookieFile = "cookie_file"
        case hasSavedCookies = "has_saved_cookies"
    }
}

struct EngineProgressEvent: Decodable {
    let event: String
    let status: String?
    let phase: String?
    let percent: Double?
    let downloadedBytes: Int64?
    let totalBytes: Int64?
    let speed: Double?
    let eta: Int?
    let filename: String?
    let message: String?
    let code: String?
    let hint: String?
    let files: [String]?
    let title: String?
    let bvid: String?

    enum CodingKeys: String, CodingKey {
        case event, status, phase, percent, speed, eta, filename, message, code, hint, files, title, bvid
        case downloadedBytes = "downloaded_bytes"
        case totalBytes = "total_bytes"
    }
}

// MARK: - Export Options & Enums

enum NavigationSection: String, CaseIterable, Identifiable {
    case parse
    case queue
    case history
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .parse: return "链接解析"
        case .queue: return "下载队列"
        case .history: return "历史记录"
        case .settings: return "账号与设置"
        }
    }

    var icon: String {
        switch self {
        case .parse: return "sparkles.tv"
        case .queue: return "arrow.down.circle"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape"
        }
    }
}

enum ExportMode: String, Codable, CaseIterable, Identifiable {
    case video = "video"
    case audio = "audio"
    case videoOnly = "video_only"
    case danmaku = "danmaku"
    case cover = "cover"
    case subtitle = "subtitle"
    case metadata = "metadata"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .video: return "视频"
        case .audio: return "纯音频"
        case .videoOnly: return "纯画面流"
        case .danmaku: return "弹幕文件"
        case .cover: return "高清封面"
        case .subtitle: return "字幕提取"
        case .metadata: return "信息归档"
        }
    }

    var icon: String {
        switch self {
        case .video: return "film"
        case .audio: return "waveform"
        case .videoOnly: return "video.slash"
        case .danmaku: return "text.bubble"
        case .cover: return "photo"
        case .subtitle: return "captions.bubble"
        case .metadata: return "doc.text"
        }
    }

    var subfolderName: String {
        switch self {
        case .video, .videoOnly: return "Video"
        case .audio: return "Audio"
        case .danmaku: return "Danmaku"
        case .cover: return "Covers"
        case .subtitle: return "Subtitles"
        case .metadata: return "Metadata"
        }
    }
}

enum VideoQualityOption: String, Codable, CaseIterable, Identifiable {
    case best = "best"
    case q2160 = "2160"
    case q1440 = "1440"
    case q1080 = "1080"
    case q720 = "720"
    case q480 = "480"
    case q360 = "360"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .best: return "最高可用画质 (自动)"
        case .q2160: return "4K 超高清 (2160P)"
        case .q1440: return "2K 高清 (1440P)"
        case .q1080: return "1080P 全高清"
        case .q720: return "720P 高清"
        case .q480: return "480P 清晰"
        case .q360: return "360P 流畅"
        }
    }

    var shortTag: String {
        switch self {
        case .best: return "最高画质"
        case .q2160: return "4K"
        case .q1440: return "2K"
        case .q1080: return "1080P"
        case .q720: return "720P"
        case .q480: return "480P"
        case .q360: return "360P"
        }
    }
}

enum VideoContainerOption: String, Codable, CaseIterable, Identifiable {
    case mp4, mkv, mov, webm
    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
}

enum VideoCodecOption: String, Codable, CaseIterable, Identifiable {
    case auto = "auto"
    case h264 = "h264"
    case hevc = "hevc"
    case av1 = "av1"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "自动选择 (画质优先)"
        case .h264: return "H.264 / AVC (QuickTime 与剪辑最佳兼容)"
        case .hevc: return "H.265 / HEVC (高压缩率)"
        case .av1: return "AV1 (新一代高画质编码)"
        }
    }
}

enum AudioFormatOption: String, Codable, CaseIterable, Identifiable {
    case mp3, m4a, flac, wav, aac, opus

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mp3: return "MP3 (通用兼容)"
        case .m4a: return "M4A / AAC (Apple 生态推荐)"
        case .flac: return "FLAC (无损压缩)"
        case .wav: return "WAV (无损未压缩)"
        case .aac: return "AAC (原生音频流)"
        case .opus: return "OPUS (高效率音频)"
        }
    }

    var isLossless: Bool {
        self == .flac || self == .wav
    }
}

enum AudioBitrateOption: String, Codable, CaseIterable, Identifiable {
    case k320 = "320"
    case k256 = "256"
    case k192 = "192"
    case k128 = "128"

    var id: String { rawValue }
    var label: String { "\(rawValue) kbps" }
}

enum DanmakuFormatOption: String, Codable, CaseIterable, Identifiable {
    case ass = "ass"
    case xml = "xml"
    case both = "both"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ass: return "ASS 滚动弹幕字幕 (IINA / VLC 直接加载)"
        case .xml: return "B 站原始 XML 弹幕"
        case .both: return "同时导出 ASS + XML"
        }
    }
}

enum CookieSourceOption: String, Codable, CaseIterable, Identifiable {
    case savedQR = "saved_qr"
    case browser = "browser"
    case customFile = "custom_file"
    case none = "none"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .savedQR: return "应用内 B 站扫码登录凭据 (推荐)"
        case .browser: return "从本地浏览器提取 Cookie"
        case .customFile: return "自定义 cookies.txt 文件"
        case .none: return "匿名模式 (不携带 Cookie)"
        }
    }
}

// MARK: - Task & History Models

enum TaskStatus: String, Codable {
    case queued
    case running
    case completed
    case failed
    case cancelled

    var label: String {
        switch self {
        case .queued: return "排队中"
        case .running: return "下载中"
        case .completed: return "已完成"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        }
    }
}

struct DownloadTaskItem: Codable, Identifiable, Equatable {
    let id: UUID
    let createdAt: Date
    var finishedAt: Date?
    let url: String
    var title: String
    var bvid: String
    var coverUrl: String
    var upName: String
    let mode: ExportMode
    let formatSummary: String
    let cliArguments: [String]
    let outputDirectory: String

    var status: TaskStatus
    var progress: Double
    var phaseText: String
    var speedBytesPerSec: Double
    var etaSeconds: Int?
    var outputFiles: [String]
    var errorMessage: String?
    var errorHint: String?

    var primaryOutputFile: String? {
        outputFiles.first(where: { FileManager.default.fileExists(atPath: $0) }) ?? outputFiles.first
    }
}

// MARK: - Formatting Helpers

enum Formatters {
    static func compactCount(_ value: Int) -> String {
        if value >= 100_000_000 {
            return String(format: "%.1f亿", Double(value) / 100_000_000.0)
        } else if value >= 10_000 {
            return String(format: "%.1f万", Double(value) / 10_000.0)
        }
        return "\(value)"
    }

    static func speed(_ bytesPerSec: Double) -> String {
        guard bytesPerSec > 0 else { return "" }
        if bytesPerSec >= 1024 * 1024 {
            return String(format: "%.1f MB/s", bytesPerSec / (1024 * 1024))
        } else if bytesPerSec >= 1024 {
            return String(format: "%.0f KB/s", bytesPerSec / 1024)
        }
        return String(format: "%.0f B/s", bytesPerSec)
    }

    static func eta(_ seconds: Int?) -> String {
        guard let seconds, seconds >= 0 else { return "" }
        let mins = seconds / 60
        let secs = seconds % 60
        if mins >= 60 {
            return String(format: "剩余 %d:%02d:%02d", mins / 60, mins % 60, secs)
        }
        return String(format: "剩余 %02d:%02d", mins, secs)
    }
}
