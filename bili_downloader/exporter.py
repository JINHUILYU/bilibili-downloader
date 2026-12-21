"""Unified multi-format media & extras export engine powered by yt-dlp + FFmpeg + Bilibili APIs."""

from __future__ import annotations

import json
import os
from dataclasses import dataclass, field
from typing import Any, Callable

from .api import fetch_video_info
from .auth import AuthConfig
from .danmaku import export_video_danmaku, export_video_subtitles, sanitize_filename
from .exceptions import CliError, _require_requests, _require_yt_dlp
from .system import ensure_ffmpeg_in_path
from .url_utils import (
    BILIBILI_API_HEADERS,
    _validate_video_url,
    normalize_parts_spec,
    strip_page_param,
)


VIDEO_QUALITY_ORDER = ["2160", "1440", "1080", "720", "480", "360"]
SUPPORTED_VIDEO_CONTAINERS = ("mp4", "mkv", "mov", "webm")
SUPPORTED_VIDEO_CODECS = ("auto", "h264", "hevc", "av1")
SUPPORTED_AUDIO_FORMATS = ("mp3", "m4a", "flac", "wav", "aac", "opus")
LOSSLESS_AUDIO_FORMATS = {"flac", "wav"}

ProgressCallback = Callable[[dict[str, Any]], None]


@dataclass
class ExportRequest:
    url: str
    mode: str = "video"  # "video" | "audio" | "video_only" | "danmaku" | "cover" | "subtitle" | "metadata"
    output_dir: str = "downloads/video"
    # Video options
    quality: str = "best"
    container: str = "mp4"
    codec: str = "auto"
    # Audio options
    audio_format: str = "mp3"
    audio_quality: str = "192"
    # Episode selection
    all_parts: bool = False
    parts_spec: str | None = None
    # Enrichments / sidecar exports
    embed_metadata: bool = False
    embed_thumbnail: bool = False
    export_danmaku: bool = False
    danmaku_format: str = "ass"  # "ass" | "xml" | "both"
    export_subtitle: bool = False
    export_cover: bool = False
    export_metadata: bool = False
    # Auth
    cookies_from_browser: str | None = None
    cookie_file: str | None = None
    use_saved_login: bool = True


@dataclass
class ExportResult:
    mode: str
    output_dir: str
    files: list[str] = field(default_factory=list)
    title: str = ""
    bvid: str = ""


def _quality_fallback_chain(quality: str) -> list[str]:
    if quality == "best":
        return VIDEO_QUALITY_ORDER
    if quality not in VIDEO_QUALITY_ORDER:
        raise CliError(f"Unsupported quality value: {quality}", code="invalid_quality")
    return VIDEO_QUALITY_ORDER[VIDEO_QUALITY_ORDER.index(quality) :]


def _codec_filter_clauses(codec: str) -> list[str]:
    if codec == "auto":
        return [""]
    if codec == "h264":
        return ["[vcodec^=avc]", ""]
    if codec == "hevc":
        return ["[vcodec^=hev]", "[vcodec^=hvc]", ""]
    if codec == "av1":
        return ["[vcodec^=av01]", ""]
    raise CliError(f"Unsupported video codec preference: {codec}", code="invalid_codec")


def _build_video_format_selector(quality: str, codec: str = "auto", video_only: bool = False) -> str:
    heights = _quality_fallback_chain(quality)
    codec_clauses = _codec_filter_clauses(codec)
    parts: list[str] = []

    if video_only:
        for clause in codec_clauses:
            for height in heights:
                parts.append(f"bestvideo[height<={height}]{clause}")
        parts.append("bestvideo")
        parts.append("best")
        return "/".join(parts)

    for clause in codec_clauses:
        for height in heights:
            parts.append(f"bestvideo[height<={height}]{clause}+bestaudio")
    for height in heights:
        parts.append(f"best[height<={height}]")
    parts.append("best")
    return "/".join(parts)


def _build_audio_format_selector() -> str:
    return "/".join(
        [
            "bestaudio[abr>=320]",
            "bestaudio[abr>=256]",
            "bestaudio[abr>=192]",
            "bestaudio[abr>=128]",
            "bestaudio",
            "best[height<=1080]",
            "best[height<=720]",
            "best[height<=480]",
            "best",
        ]
    )


def export_cover_image(
    url: str,
    output_dir: str,
    *,
    auth: AuthConfig | None = None,
    info: dict[str, Any] | None = None,
) -> str:
    """Download the high-resolution cover thumbnail of a Bilibili video."""
    requests = _require_requests()
    os.makedirs(output_dir, exist_ok=True)
    video_info = info or fetch_video_info(url, auth=auth)
    cover_url = video_info.get("cover_url", "")
    if not cover_url:
        raise CliError("This video does not expose a cover image URL.", code="no_cover")

    ext = ".jpg"
    lower_url = cover_url.lower().split("?")[0]
    for candidate_ext in (".png", ".webp", ".jpeg", ".jpg"):
        if lower_url.endswith(candidate_ext):
            ext = ".jpg" if candidate_ext == ".jpeg" else candidate_ext
            break

    id_tag = video_info.get("bvid") or f"av{video_info.get('aid', '')}"
    stem = sanitize_filename(video_info.get("title") or id_tag, max_len=95)
    out_path = os.path.join(output_dir, f"{stem} [{id_tag}].cover{ext}")
    try:
        resp = requests.get(cover_url, headers=BILIBILI_API_HEADERS, timeout=15)
        resp.raise_for_status()
        with open(out_path, "wb") as handle:
            handle.write(resp.content)
    except (requests.RequestException, OSError) as exc:
        raise CliError(f"Failed to save cover image: {exc}", code="cover_download_failed") from exc
    return out_path


def export_metadata_files(
    url: str,
    output_dir: str,
    *,
    auth: AuthConfig | None = None,
    info: dict[str, Any] | None = None,
) -> list[str]:
    """Export video metadata archive as both JSON and readable Markdown."""
    os.makedirs(output_dir, exist_ok=True)
    video_info = info or fetch_video_info(url, auth=auth, include_subtitles=True)
    id_tag = video_info.get("bvid") or f"av{video_info.get('aid', '')}"
    stem = sanitize_filename(video_info.get("title") or id_tag, max_len=95)

    json_path = os.path.join(output_dir, f"{stem} [{id_tag}].info.json")
    md_path = os.path.join(output_dir, f"{stem} [{id_tag}].info.md")

    with open(json_path, "w", encoding="utf-8") as handle:
        json.dump(video_info, handle, indent=2, ensure_ascii=False)

    owner = video_info.get("owner") or {}
    stat = video_info.get("stat") or {}
    md_lines = [
        f"# {video_info.get('title', '')}",
        "",
        f"- **链接**: {video_info.get('url', '')}",
        f"- **BV / AV**: `{video_info.get('bvid', '')}` / `av{video_info.get('aid', '')}`",
        f"- **UP 主**: {owner.get('name', '')} (UID: `{owner.get('mid', '')}`)",
        f"- **发布时间**: {video_info.get('pubdate_text', '')}",
        f"- **总时长**: {video_info.get('duration_text', '')}",
        f"- **数据**: 播放 {stat.get('view', 0)} · 弹幕 {stat.get('danmaku', 0)} · 点赞 {stat.get('like', 0)} · 投币 {stat.get('coin', 0)} · 收藏 {stat.get('favorite', 0)}",
        "",
        "## 简介",
        "",
        video_info.get("description", "") or "_无简介_",
        "",
    ]
    pages = video_info.get("pages") or []
    if len(pages) > 1:
        md_lines.extend(["## 分P列表", ""])
        for p in pages:
            md_lines.append(f"- **P{p['page']:02d}** `{p.get('duration_text', '')}` — {p.get('title', '')}")
        md_lines.append("")

    with open(md_path, "w", encoding="utf-8") as handle:
        handle.write("\n".join(md_lines))

    return [json_path, md_path]


class _QuietYtDlpLogger:
    """Suppress noisy stdout banners when structured JSON progress streaming is enabled."""

    def debug(self, msg: str) -> None:
        pass

    def info(self, msg: str) -> None:
        pass

    def warning(self, msg: str) -> None:
        pass

    def error(self, msg: str) -> None:
        pass


def _emit(cb: ProgressCallback | None, payload: dict[str, Any]) -> None:
    if cb is not None:
        cb(payload)


def _friendly_download_error(prefix: str, exc: Exception) -> CliError:
    msg = str(exc)
    if "412" in msg or "Precondition Failed" in msg:
        return CliError(
            f"{prefix}: {msg}",
            code="http_412",
            hint="触发 B 站 HTTP 412 限制，建议在设置中扫码登录或使用 `--cookies-from-browser`。",
        )
    if "ffmpeg" in msg.lower() and ("not installed" in msg.lower() or "not found" in msg.lower()):
        return CliError(
            f"{prefix}: FFmpeg is required to merge or convert streams (`brew install ffmpeg`). ({msg})",
            code="missing_ffmpeg",
            hint="音视频合并或音频转码需要 FFmpeg，请执行 `brew install ffmpeg` 安装。",
        )
    return CliError(f"{prefix}: {msg}", code="download_failed")


def export_media(
    request: ExportRequest,
    *,
    progress_callback: ProgressCallback | None = None,
    quiet_console: bool = False,
) -> ExportResult:
    """Execute a complete media and/or sidecar export workflow with live progress callbacks."""
    normalized = _validate_video_url(request.url)
    try:
        os.makedirs(request.output_dir, exist_ok=True)
    except OSError as exc:
        raise CliError(f"Cannot create output directory `{request.output_dir}`: {exc}", code="io_error") from exc

    auth = AuthConfig(
        cookies_from_browser=request.cookies_from_browser,
        cookie_file=request.cookie_file,
        use_saved_login=request.use_saved_login,
    )
    ffmpeg_path = ensure_ffmpeg_in_path()

    # Extras-only modes do not invoke yt-dlp stream download
    cached_info: dict[str, Any] | None = None
    produced_files: list[str] = []

    if request.mode in {"danmaku", "cover", "subtitle", "metadata"}:
        _emit(progress_callback, {"event": "stage", "phase": "metadata", "message": "正在获取视频信息…", "percent": 15.0})
        cached_info = fetch_video_info(normalized, auth=auth, include_subtitles=(request.mode == "subtitle"))

        if request.mode == "danmaku":
            _emit(progress_callback, {"event": "stage", "phase": "danmaku", "message": "正在下载并转换弹幕…", "percent": 55.0})
            files = export_video_danmaku(
                normalized,
                request.output_dir,
                danmaku_format=request.danmaku_format,
                all_parts=request.all_parts,
                parts_spec=request.parts_spec,
                auth=auth,
                info=cached_info,
            )
            produced_files.extend(files)
        elif request.mode == "cover":
            _emit(progress_callback, {"event": "stage", "phase": "cover", "message": "正在保存高清封面…", "percent": 60.0})
            produced_files.append(export_cover_image(normalized, request.output_dir, auth=auth, info=cached_info))
        elif request.mode == "subtitle":
            _emit(progress_callback, {"event": "stage", "phase": "subtitle", "message": "正在提取字幕…", "percent": 60.0})
            files = export_video_subtitles(
                normalized,
                request.output_dir,
                all_parts=request.all_parts,
                parts_spec=request.parts_spec,
                auth=auth,
                info=cached_info,
            )
            if not files:
                raise CliError(
                    "No CC or AI subtitles available for this video (login may be required for AI subtitles).",
                    code="no_subtitles",
                    hint="该视频暂无可用字幕（部分 AI 字幕需要登录 B 站账号后才可提取）。",
                )
            produced_files.extend(files)
        elif request.mode == "metadata":
            _emit(progress_callback, {"event": "stage", "phase": "metadata", "message": "正在导出视频信息归档…", "percent": 70.0})
            produced_files.extend(export_metadata_files(normalized, request.output_dir, auth=auth, info=cached_info))

        result = ExportResult(
            mode=request.mode,
            output_dir=request.output_dir,
            files=produced_files,
            title=cached_info.get("title", ""),
            bvid=cached_info.get("bvid", ""),
        )
        _emit(
            progress_callback,
            {
                "event": "complete",
                "mode": request.mode,
                "percent": 100.0,
                "files": produced_files,
                "title": result.title,
                "bvid": result.bvid,
            },
        )
        return result

    if request.mode not in {"video", "audio", "video_only"}:
        raise CliError(f"Unsupported export mode: `{request.mode}`", code="invalid_mode")

    YoutubeDL, DownloadError = _require_yt_dlp()

    # Handle multi-part playlist targeting cleanly (strip ?p=N when downloading multiple parts)
    target_url = normalized
    noplaylist = True
    playlist_items: str | None = None
    if request.parts_spec:
        playlist_items = normalize_parts_spec(request.parts_spec)
        noplaylist = False
        target_url = strip_page_param(normalized)
    elif request.all_parts:
        noplaylist = False
        target_url = strip_page_param(normalized)

    tracked_files: list[str] = []

    def _on_progress(d: dict[str, Any]) -> None:
        status = d.get("status")
        filename = d.get("filename") or ""
        if status == "downloading":
            downloaded = int(d.get("downloaded_bytes") or 0)
            total = int(d.get("total_bytes") or d.get("total_bytes_estimate") or 0)
            percent = round((downloaded / total) * 100.0, 2) if total > 0 else 0.0
            info_dict = d.get("info_dict") or {}
            vcodec = info_dict.get("vcodec")
            acodec = info_dict.get("acodec")
            if vcodec and vcodec != "none" and (not acodec or acodec == "none"):
                stream_kind = "video_stream"
            elif acodec and acodec != "none" and (not vcodec or vcodec == "none"):
                stream_kind = "audio_stream"
            else:
                stream_kind = "media"
            _emit(
                progress_callback,
                {
                    "event": "progress",
                    "status": "downloading",
                    "phase": stream_kind,
                    "percent": percent,
                    "downloaded_bytes": downloaded,
                    "total_bytes": total,
                    "speed": float(d.get("speed") or 0.0),
                    "eta": int(d["eta"]) if d.get("eta") is not None else None,
                    "filename": os.path.basename(filename),
                    "title": info_dict.get("title", ""),
                },
            )
        elif status == "finished":
            if filename and os.path.exists(filename) and filename not in tracked_files:
                tracked_files.append(filename)
            _emit(
                progress_callback,
                {
                    "event": "progress",
                    "status": "stream_finished",
                    "phase": "merging",
                    "percent": 99.0,
                    "filename": os.path.basename(filename),
                },
            )

    def _on_postprocess(d: dict[str, Any]) -> None:
        status = d.get("status")
        pp_name = d.get("postprocessor") or ""
        info_dict = d.get("info_dict") or {}
        filepath = info_dict.get("filepath") or ""
        if status == "started":
            _emit(
                progress_callback,
                {
                    "event": "postprocess",
                    "status": "started",
                    "phase": "postprocess",
                    "postprocessor": pp_name,
                    "message": f"正在后处理 ({pp_name})…",
                },
            )
        elif status == "finished" and filepath:
            if filepath not in tracked_files:
                tracked_files.append(filepath)

    postprocessors: list[dict[str, Any]] = []
    options: dict[str, Any] = {
        "outtmpl": os.path.join(request.output_dir, "%(title).120s [%(id)s].%(ext)s"),
        "noplaylist": noplaylist,
        "http_headers": dict(BILIBILI_API_HEADERS),
        "retries": 5,
        "fragment_retries": 5,
        "concurrent_fragment_downloads": 4,
        "continuedl": True,
        "progress_hooks": [_on_progress],
        "postprocessor_hooks": [_on_postprocess],
    }

    if playlist_items:
        options["playlist_items"] = playlist_items
    if ffmpeg_path:
        options["ffmpeg_location"] = ffmpeg_path
    if quiet_console:
        options["quiet"] = True
        options["no_warnings"] = True
        options["noprogress"] = True
        options["logger"] = _QuietYtDlpLogger()

    if request.mode == "video":
        if request.container not in SUPPORTED_VIDEO_CONTAINERS:
            raise CliError(f"Unsupported video container: {request.container}", code="invalid_container")
        options["format"] = _build_video_format_selector(request.quality, codec=request.codec, video_only=False)
        options["merge_output_format"] = request.container
        if request.container in {"mp4", "mov"}:
            options["postprocessor_args"] = {"merger": ["-movflags", "+faststart"]}
    elif request.mode == "video_only":
        if request.container not in SUPPORTED_VIDEO_CONTAINERS:
            raise CliError(f"Unsupported video container: {request.container}", code="invalid_container")
        options["format"] = _build_video_format_selector(request.quality, codec=request.codec, video_only=True)
        postprocessors.append({"key": "FFmpegVideoRemuxer", "preferedformat": request.container})
    elif request.mode == "audio":
        if request.audio_format not in SUPPORTED_AUDIO_FORMATS:
            raise CliError(f"Unsupported audio format: {request.audio_format}", code="invalid_audio_format")
        options["format"] = _build_audio_format_selector()
        extract_pp: dict[str, Any] = {
            "key": "FFmpegExtractAudio",
            "preferredcodec": request.audio_format,
        }
        if request.audio_format not in LOSSLESS_AUDIO_FORMATS and request.audio_quality != "best":
            extract_pp["preferredquality"] = request.audio_quality
        postprocessors.append(extract_pp)

    if request.embed_metadata:
        postprocessors.append({"key": "FFmpegMetadata", "add_metadata": True})

    if request.embed_thumbnail and request.mode in {"video", "audio"}:
        can_embed_thumb = (
            (request.mode == "video" and request.container in {"mp4", "mkv", "mov"})
            or (request.mode == "audio" and request.audio_format in {"mp3", "m4a", "flac", "opus"})
        )
        if can_embed_thumb and ffmpeg_path:
            options["writethumbnail"] = True
            # Convert WebP thumbnails from Bilibili CDN to JPEG before embedding so FFmpeg/Mutagen never fails
            postprocessors.append({"key": "FFmpegThumbnailsConvertor", "format": "jpg"})
            postprocessors.append({"key": "EmbedThumbnail"})

    if postprocessors:
        options["postprocessors"] = postprocessors

    auth.apply_to_yt_dlp_options(options)

    error_prefix = "Audio download failed" if request.mode == "audio" else "Video download failed"
    try:
        with YoutubeDL(options) as ydl:
            ydl.download([target_url])
    except DownloadError as exc:
        raise _friendly_download_error(error_prefix, exc) from exc

    # Filter out intermediate unmerged stream files deleted after FFmpeg merge
    final_media_files = [p for p in tracked_files if os.path.exists(p)]

    # Optional sidecar exports (Danmaku ASS/XML, Subtitles .srt, Cover .jpg, Metadata .md/.json)
    need_sidecars = any(
        (request.export_danmaku, request.export_subtitle, request.export_cover, request.export_metadata)
    )
    if need_sidecars:
        try:
            cached_info = fetch_video_info(normalized, auth=auth, include_subtitles=request.export_subtitle)
            if request.export_danmaku:
                _emit(progress_callback, {"event": "stage", "phase": "danmaku", "message": "正在导出弹幕文件…"})
                final_media_files.extend(
                    export_video_danmaku(
                        normalized,
                        request.output_dir,
                        danmaku_format=request.danmaku_format,
                        all_parts=request.all_parts,
                        parts_spec=request.parts_spec,
                        auth=auth,
                        info=cached_info,
                    )
                )
            if request.export_subtitle:
                _emit(progress_callback, {"event": "stage", "phase": "subtitle", "message": "正在导出字幕文件…"})
                final_media_files.extend(
                    export_video_subtitles(
                        normalized,
                        request.output_dir,
                        all_parts=request.all_parts,
                        parts_spec=request.parts_spec,
                        auth=auth,
                        info=cached_info,
                    )
                )
            if request.export_cover:
                _emit(progress_callback, {"event": "stage", "phase": "cover", "message": "正在保存封面图片…"})
                final_media_files.append(
                    export_cover_image(normalized, request.output_dir, auth=auth, info=cached_info)
                )
            if request.export_metadata:
                _emit(progress_callback, {"event": "stage", "phase": "metadata", "message": "正在导出元数据归档…"})
                final_media_files.extend(
                    export_metadata_files(normalized, request.output_dir, auth=auth, info=cached_info)
                )
        except CliError as sidecar_exc:
            _emit(
                progress_callback,
                {
                    "event": "warning",
                    "message": f"附加内容导出警告: {sidecar_exc}",
                },
            )

    result = ExportResult(
        mode=request.mode,
        output_dir=request.output_dir,
        files=final_media_files,
        title=(cached_info or {}).get("title", ""),
        bvid=(cached_info or {}).get("bvid", ""),
    )
    _emit(
        progress_callback,
        {
            "event": "complete",
            "mode": request.mode,
            "percent": 100.0,
            "files": final_media_files,
            "title": result.title,
            "bvid": result.bvid,
        },
    )
    return result


def download_video(
    url: str,
    output_dir: str,
    quality: str,
    container: str,
    all_parts: bool = False,
    cookies_from_browser: str | None = None,
    *,
    codec: str = "auto",
    parts_spec: str | None = None,
    cookie_file: str | None = None,
    embed_metadata: bool = False,
    embed_thumbnail: bool = False,
    export_danmaku: bool = False,
    danmaku_format: str = "ass",
    export_subtitle: bool = False,
    export_cover: bool = False,
    progress_callback: ProgressCallback | None = None,
    quiet_console: bool = False,
) -> ExportResult:
    """Backward-compatible video download entry point with expanded options."""
    return export_media(
        ExportRequest(
            url=url,
            mode="video",
            output_dir=output_dir,
            quality=quality,
            container=container,
            codec=codec,
            all_parts=all_parts,
            parts_spec=parts_spec,
            cookies_from_browser=cookies_from_browser,
            cookie_file=cookie_file,
            embed_metadata=embed_metadata,
            embed_thumbnail=embed_thumbnail,
            export_danmaku=export_danmaku,
            danmaku_format=danmaku_format,
            export_subtitle=export_subtitle,
            export_cover=export_cover,
        ),
        progress_callback=progress_callback,
        quiet_console=quiet_console,
    )


def download_audio(
    url: str,
    output_dir: str,
    audio_format: str,
    audio_quality: str,
    all_parts: bool = False,
    cookies_from_browser: str | None = None,
    *,
    parts_spec: str | None = None,
    cookie_file: str | None = None,
    embed_metadata: bool = False,
    embed_thumbnail: bool = False,
    export_cover: bool = False,
    progress_callback: ProgressCallback | None = None,
    quiet_console: bool = False,
) -> ExportResult:
    """Backward-compatible audio download entry point with expanded options."""
    return export_media(
        ExportRequest(
            url=url,
            mode="audio",
            output_dir=output_dir,
            audio_format=audio_format,
            audio_quality=audio_quality,
            all_parts=all_parts,
            parts_spec=parts_spec,
            cookies_from_browser=cookies_from_browser,
            cookie_file=cookie_file,
            embed_metadata=embed_metadata,
            embed_thumbnail=embed_thumbnail,
            export_cover=export_cover,
        ),
        progress_callback=progress_callback,
        quiet_console=quiet_console,
    )
