#!/usr/bin/env python3
"""CLI and IPC engine for inspecting, downloading, and exporting Bilibili media."""

from __future__ import annotations

import argparse
import json
import sys
from typing import Any

from bili_downloader import (
    ALLOWED_VIDEO_HOSTS,
    BILIBILI_API_HEADERS,
    VIDEO_QUALITY_ORDER,
    AuthConfig,
    CliError,
    ExportRequest,
    VideoId,
    __version__,
    _build_audio_format_selector,
    _build_video_format_selector,
    _quality_fallback_chain,
    _require_requests,
    _require_yt_dlp,
    _sanitize_input_url,
    _validate_video_url,
    doctor_report,
    download_audio,
    download_video,
    export_media,
    extract_video_id,
    fetch_account_status,
    fetch_basic_video_info,
    fetch_video_info,
    generate_login_qrcode,
    logout_saved_account,
    poll_login_qrcode,
    resolve_redirect,
)

__all__ = [
    "ALLOWED_VIDEO_HOSTS",
    "BILIBILI_API_HEADERS",
    "CliError",
    "VIDEO_QUALITY_ORDER",
    "VideoId",
    "_build_audio_format_selector",
    "_build_video_format_selector",
    "_quality_fallback_chain",
    "_require_requests",
    "_require_yt_dlp",
    "_sanitize_input_url",
    "_validate_video_url",
    "build_parser",
    "download_audio",
    "download_video",
    "extract_video_id",
    "fetch_basic_video_info",
    "main",
    "resolve_redirect",
]


def _print_json(obj: Any) -> None:
    print(json.dumps(obj, indent=2, ensure_ascii=False), flush=True)


def _print_jsonl_event(obj: dict[str, Any]) -> None:
    print(json.dumps(obj, ensure_ascii=False), flush=True)


def _add_common_auth_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument(
        "--cookies-from-browser",
        default=None,
        metavar="BROWSER",
        help="从指定浏览器提取 Cookie（如 chrome, safari, firefox, edge, brave, arc）以绕过 412 或获取高码率流",
    )
    parser.add_argument(
        "--cookies",
        default=None,
        metavar="FILE",
        help="指定 Netscape 格式 cookies.txt 文件路径（若不传则自动使用已扫码登录的凭据）",
    )
    parser.add_argument(
        "--no-saved-cookies",
        action="store_true",
        help="不使用本地已保存的扫码登录 Cookie",
    )


def _add_common_episode_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--all-parts", action="store_true", help="下载多P视频的全部集数")
    parser.add_argument(
        "--parts",
        default=None,
        metavar="SPEC",
        help="按指定分P范围下载（如 `1,3,5-8`）",
    )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=(
            f"BiliDownloader CLI v{__version__}\n"
            "支持 B 站视频/番剧解析、4K/1080P 视频下载、无损/MP3 音频导出、ASS 弹幕转换、字幕与高清封面提取。"
        ),
        formatter_class=argparse.RawTextHelpFormatter,
        epilog=(
            "示例:\n"
            '  python3 bili_cli.py info "https://www.bilibili.com/video/BV1xx411c7mD"\n'
            '  python3 bili_cli.py download-video "BV1Dk4y1j7oj" --parts "1,3-5" --quality 1080 --codec h264 --danmaku\n'
            '  python3 bili_cli.py download-audio "【分享】 https://b23.tv/xxxxxx" --audio-format flac --embed-thumbnail\n'
            '  python3 bili_cli.py export "https://www.bilibili.com/video/BV1xx411c7mD" --mode danmaku --output downloads/danmaku\n'
            "  python3 bili_cli.py doctor\n\n"
            "说明:\n"
            "  1. 支持完整链接、b23.tv 短链、手机端分享口令文本、裸 BV/av/ep/ss 号以及 shell 转义链接。\n"
            "  2. 默认仅下载单个分P；可用 --parts \"1,3-5\" 选择特定分P，或用 --all-parts 下载全部分P。\n"
            "  3. 支持 B 站扫码登录 (`auth qr-generate` / Mac 客户端内扫码) 或 `--cookies-from-browser`。"
        ),
    )
    parser.add_argument("--version", action="version", version=f"bili-cli {__version__}")
    sub = parser.add_subparsers(dest="command", required=True)

    # 1. info
    p_info = sub.add_parser(
        "info",
        help="查询视频/番剧详细信息（含分P列表、UP主、统计数据）",
        description="根据 Bilibili 链接、分享口令或 BV 号查询视频详情。",
    )
    p_info.add_argument("url", help="Bilibili 链接、分享文本或 BV/av/ep/ss 号")
    p_info.add_argument("--json", action="store_true", help="输出完整 JSON 结构")
    p_info.add_argument("--subtitles", action="store_true", help="同时查询可用 CC / AI 字幕轨道列表")
    _add_common_auth_args(p_info)

    # 2. download-video
    p_video = sub.add_parser(
        "download-video",
        help="下载并导出视频（支持附加弹幕、字幕、封面与元数据内嵌）",
        description="下载视频（默认仅单个分P）。可选 4K/2K/1080P、编码偏好及分P范围。",
    )
    p_video.add_argument("url", help="Bilibili 视频链接、分享文本或 BV 号")
    p_video.add_argument(
        "--quality",
        default="best",
        choices=["best", "2160", "1440", "1080", "720", "480", "360"],
        help="目标清晰度（支持 2160=4K, 1440=2K, 1080, 720, 480, 360）",
    )
    p_video.add_argument("--format", default="mp4", choices=["mp4", "mkv", "mov", "webm"], help="视频封装格式")
    p_video.add_argument(
        "--codec",
        default="auto",
        choices=["auto", "h264", "hevc", "av1"],
        help="视频编码偏好（macOS QuickTime 推荐 h264）",
    )
    p_video.add_argument("--output", default="downloads/video", help="输出目录")
    p_video.add_argument("--embed-metadata", action="store_true", help="向输出文件写入标题/作者元数据")
    p_video.add_argument("--embed-thumbnail", action="store_true", help="将视频封面内嵌至媒体文件")
    p_video.add_argument("--danmaku", action="store_true", help="同时下载并导出 ASS/XML 弹幕文件")
    p_video.add_argument("--danmaku-format", default="ass", choices=["ass", "xml", "both"], help="弹幕导出格式")
    p_video.add_argument("--subtitles", action="store_true", help="同时提取并导出 .srt 字幕文件")
    p_video.add_argument("--save-cover", action="store_true", help="同时保存高清封面原图")
    p_video.add_argument("--progress-json", action="store_true", help="以 JSON Lines 输出实时进度事件")
    _add_common_episode_args(p_video)
    _add_common_auth_args(p_video)

    # 3. download-audio
    p_audio = sub.add_parser(
        "download-audio",
        help="下载并导出纯音频（支持 MP3/M4A/FLAC/WAV/AAC/OPUS）",
        description="提取高质量音频流并转码（支持嵌入封面与歌手元数据）。",
    )
    p_audio.add_argument("url", help="Bilibili 视频链接、分享文本或 BV 号")
    p_audio.add_argument(
        "--audio-format",
        default="mp3",
        choices=["mp3", "m4a", "aac", "wav", "flac", "opus"],
        help="音频导出格式",
    )
    p_audio.add_argument("--audio-quality", default="192", help="音频目标码率 kbps（如 320, 256, 192, 128）")
    p_audio.add_argument("--output", default="downloads/audio", help="输出目录")
    p_audio.add_argument("--embed-metadata", action="store_true", help="写入标题/UP主元数据")
    p_audio.add_argument("--embed-thumbnail", action="store_true", help="嵌入专辑封面图")
    p_audio.add_argument("--save-cover", action="store_true", help="同时保存高清封面原图")
    p_audio.add_argument("--progress-json", action="store_true", help="以 JSON Lines 输出实时进度事件")
    _add_common_episode_args(p_audio)
    _add_common_auth_args(p_audio)

    # 4. export (unified multi-artifact command for CLI & macOS GUI)
    p_export = sub.add_parser(
        "export",
        help="统一多模态导出命令（视频 / 音频 / 纯画面流 / 弹幕 / 封面 / 字幕 / 信息归档）",
        description="一站式导出指定链接的视频、音频、无声素材流、ASS弹幕、SRT字幕、高清封面或 Markdown/JSON 元数据。",
    )
    p_export.add_argument("url", help="Bilibili 链接、分享文本或 BV/av/ep/ss 号")
    p_export.add_argument(
        "--mode",
        default="video",
        choices=["video", "audio", "video_only", "danmaku", "cover", "subtitle", "metadata"],
        help="主导出模式",
    )
    p_export.add_argument("--output", default="downloads", help="输出目录")
    p_export.add_argument("--quality", default="best", choices=["best", "2160", "1440", "1080", "720", "480", "360"])
    p_export.add_argument("--format", default="mp4", choices=["mp4", "mkv", "mov", "webm"])
    p_export.add_argument("--codec", default="auto", choices=["auto", "h264", "hevc", "av1"])
    p_export.add_argument("--audio-format", default="mp3", choices=["mp3", "m4a", "aac", "wav", "flac", "opus"])
    p_export.add_argument("--audio-quality", default="192")
    p_export.add_argument("--embed-metadata", action="store_true")
    p_export.add_argument("--embed-thumbnail", action="store_true")
    p_export.add_argument("--danmaku", action="store_true", help="附加导出弹幕文件")
    p_export.add_argument("--danmaku-format", default="ass", choices=["ass", "xml", "both"])
    p_export.add_argument("--subtitles", action="store_true", help="附加导出 .srt 字幕")
    p_export.add_argument("--save-cover", action="store_true", help="附加导出高清封面")
    p_export.add_argument("--save-metadata", action="store_true", help="附加导出 .info.md / .info.json")
    p_export.add_argument("--progress-json", action="store_true", help="以 JSON Lines 输出实时进度事件")
    _add_common_episode_args(p_export)
    _add_common_auth_args(p_export)

    # 5. auth
    p_auth = sub.add_parser("auth", help="管理 B 站账号扫码登录凭据")
    auth_sub = p_auth.add_subparsers(dest="auth_command", required=True)
    p_auth_status = auth_sub.add_parser("status", help="查看当前已保存账号登录态")
    p_auth_status.add_argument("--cookies", default=None, help="指定 cookies.txt 路径")
    auth_sub.add_parser("qr-generate", help="生成 B 站手机端扫码登录 URL 与 key (JSON)")
    p_qr_poll = auth_sub.add_parser("qr-poll", help="轮询扫码状态并在确认后保存 Cookie (JSON)")
    p_qr_poll.add_argument("qrcode_key", help="qr-generate 返回的 qrcode_key")
    p_qr_poll.add_argument("--cookies-out", default=None, help="保存 cookies.txt 的自定义路径")
    p_auth_logout = auth_sub.add_parser("logout", help="清除本地已保存的登录 Cookie")
    p_auth_logout.add_argument("--cookies", default=None, help="指定要删除的 cookies.txt 路径")

    # 6. doctor
    p_doctor = sub.add_parser("doctor", help="检查运行环境、FFmpeg 与 yt-dlp 状态")
    p_doctor.add_argument("--json", action="store_true", help="以 JSON 格式输出诊断结果")

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    progress_json = bool(getattr(args, "progress_json", False))

    try:
        if args.command == "doctor":
            report = doctor_report()
            if args.json:
                _print_json(report)
            else:
                print(f"BiliDownloader v{report['app_version']} ({report['platform']})")
                print(f"Python:  {report['python_version']}")
                print(f"yt-dlp:  {report['yt_dlp_version'] or 'MISSING'}")
                print(f"FFmpeg:  {report['ffmpeg_path'] or 'MISSING'}")
                if report["ffmpeg_version"]:
                    print(f"         {report['ffmpeg_version']}")
                print(f"Cookies: {'Saved (' + report['cookie_file'] + ')' if report['has_saved_cookies'] else 'Not logged in'}")
            return 0

        if args.command == "auth":
            if args.auth_command == "status":
                _print_json(fetch_account_status(cookie_file=args.cookies))
                return 0
            if args.auth_command == "qr-generate":
                _print_json(generate_login_qrcode())
                return 0
            if args.auth_command == "qr-poll":
                _print_json(poll_login_qrcode(args.qrcode_key, cookie_output_path=args.cookies_out))
                return 0
            if args.auth_command == "logout":
                removed = logout_saved_account(cookie_file=args.cookies)
                _print_json({"logged_out": True, "removed_file": removed})
                return 0

        if args.command == "info":
            auth = AuthConfig(
                cookies_from_browser=args.cookies_from_browser,
                cookie_file=args.cookies,
                use_saved_login=not args.no_saved_cookies,
            )
            info = fetch_video_info(args.url, auth=auth, include_subtitles=args.subtitles)
            if args.json:
                _print_json(info)
            else:
                print(f"title: {info['title']}")
                print(f"up: {info.get('owner', {}).get('name', '')}")
                print(f"duration: {info.get('duration_text', '')} ({info.get('page_count', 1)}P)")
                print(f"description: {info['description']}")
                print(f"play_count: {info['play_count']}")
                print(f"danmaku_count: {info['danmaku_count']}")
                print(f"url: {info['url']}")
            return 0

        if args.command == "download-video":
            cb = _print_jsonl_event if progress_json else None
            export_media(
                ExportRequest(
                    url=args.url,
                    mode="video",
                    output_dir=args.output,
                    quality=args.quality,
                    container=args.format,
                    codec=args.codec,
                    all_parts=args.all_parts,
                    parts_spec=args.parts,
                    embed_metadata=args.embed_metadata,
                    embed_thumbnail=args.embed_thumbnail,
                    export_danmaku=args.danmaku,
                    danmaku_format=args.danmaku_format,
                    export_subtitle=args.subtitles,
                    export_cover=args.save_cover,
                    cookies_from_browser=args.cookies_from_browser,
                    cookie_file=args.cookies,
                    use_saved_login=not args.no_saved_cookies,
                ),
                progress_callback=cb,
                quiet_console=progress_json,
            )
            if not progress_json:
                print("Video download finished.")
            return 0

        if args.command == "download-audio":
            cb = _print_jsonl_event if progress_json else None
            export_media(
                ExportRequest(
                    url=args.url,
                    mode="audio",
                    output_dir=args.output,
                    audio_format=args.audio_format,
                    audio_quality=args.audio_quality,
                    all_parts=args.all_parts,
                    parts_spec=args.parts,
                    embed_metadata=args.embed_metadata,
                    embed_thumbnail=args.embed_thumbnail,
                    export_cover=args.save_cover,
                    cookies_from_browser=args.cookies_from_browser,
                    cookie_file=args.cookies,
                    use_saved_login=not args.no_saved_cookies,
                ),
                progress_callback=cb,
                quiet_console=progress_json,
            )
            if not progress_json:
                print("Audio download finished.")
            return 0

        if args.command == "export":
            cb = _print_jsonl_event if progress_json else None
            res = export_media(
                ExportRequest(
                    url=args.url,
                    mode=args.mode,
                    output_dir=args.output,
                    quality=args.quality,
                    container=args.format,
                    codec=args.codec,
                    audio_format=args.audio_format,
                    audio_quality=args.audio_quality,
                    all_parts=args.all_parts,
                    parts_spec=args.parts,
                    embed_metadata=args.embed_metadata,
                    embed_thumbnail=args.embed_thumbnail,
                    export_danmaku=args.danmaku,
                    danmaku_format=args.danmaku_format,
                    export_subtitle=args.subtitles,
                    export_cover=args.save_cover,
                    export_metadata=args.save_metadata,
                    cookies_from_browser=args.cookies_from_browser,
                    cookie_file=args.cookies,
                    use_saved_login=not args.no_saved_cookies,
                ),
                progress_callback=cb,
                quiet_console=progress_json,
            )
            if not progress_json:
                print(f"Export ({res.mode}) finished: {len(res.files)} file(s) saved to `{res.output_dir}`.")
                for path in res.files:
                    print(f"  - {path}")
            return 0

        parser.print_help()
        return 1
    except CliError as exc:
        if progress_json:
            _print_jsonl_event(
                {
                    "event": "error",
                    "code": getattr(exc, "code", "cli_error"),
                    "message": str(exc),
                    "hint": getattr(exc, "hint", None),
                }
            )
        print(f"Error: {exc}", file=sys.stderr)
        return 2
    except KeyboardInterrupt:
        if progress_json:
            _print_jsonl_event({"event": "error", "code": "cancelled", "message": "Interrupted."})
        print("Interrupted.", file=sys.stderr)
        return 130


if __name__ == "__main__":
    raise SystemExit(main())
