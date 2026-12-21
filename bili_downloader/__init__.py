"""BiliDownloader core engine for CLI and macOS desktop app."""

from __future__ import annotations

__version__ = "2.0.0"

from .api import fetch_basic_video_info, fetch_video_info
from .auth import (
    AuthConfig,
    fetch_account_status,
    generate_login_qrcode,
    logout_saved_account,
    poll_login_qrcode,
)
from .danmaku import (
    convert_bilibili_subtitle_json_to_srt,
    convert_danmaku_xml_to_ass,
    export_video_danmaku,
    export_video_subtitles,
    fetch_danmaku_xml,
)
from .exceptions import CliError, _require_requests, _require_yt_dlp
from .exporter import (
    VIDEO_QUALITY_ORDER,
    ExportRequest,
    ExportResult,
    _build_audio_format_selector,
    _build_video_format_selector,
    _quality_fallback_chain,
    download_audio,
    download_video,
    export_cover_image,
    export_media,
    export_metadata_files,
)
from .system import doctor_report, ensure_ffmpeg_in_path, find_ffmpeg, get_app_support_dir, get_default_cookie_file
from .url_utils import (
    ALLOWED_VIDEO_HOSTS,
    BILIBILI_API_HEADERS,
    SHORT_LINK_HOSTS,
    VideoId,
    _sanitize_input_url,
    _validate_video_url,
    extract_page_number,
    extract_video_id,
    normalize_parts_spec,
    parse_parts_spec,
    resolve_redirect,
    strip_page_param,
)

__all__ = [
    "__version__",
    "ALLOWED_VIDEO_HOSTS",
    "AuthConfig",
    "BILIBILI_API_HEADERS",
    "CliError",
    "ExportRequest",
    "ExportResult",
    "SHORT_LINK_HOSTS",
    "VIDEO_QUALITY_ORDER",
    "VideoId",
    "_build_audio_format_selector",
    "_build_video_format_selector",
    "_quality_fallback_chain",
    "_require_requests",
    "_require_yt_dlp",
    "_sanitize_input_url",
    "_validate_video_url",
    "convert_bilibili_subtitle_json_to_srt",
    "convert_danmaku_xml_to_ass",
    "doctor_report",
    "download_audio",
    "download_video",
    "ensure_ffmpeg_in_path",
    "export_cover_image",
    "export_media",
    "export_metadata_files",
    "export_video_danmaku",
    "export_video_subtitles",
    "extract_page_number",
    "extract_video_id",
    "fetch_account_status",
    "fetch_basic_video_info",
    "fetch_danmaku_xml",
    "fetch_video_info",
    "find_ffmpeg",
    "generate_login_qrcode",
    "get_app_support_dir",
    "get_default_cookie_file",
    "logout_saved_account",
    "normalize_parts_spec",
    "parse_parts_spec",
    "poll_login_qrcode",
    "resolve_redirect",
    "strip_page_param",
]
