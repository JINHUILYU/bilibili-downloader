"""Bilibili Danmaku (XML -> ASS scrolling subtitles) and CC/AI Subtitle (.srt) exporter."""

from __future__ import annotations

import os
import re
import xml.etree.ElementTree as ET
import zlib
from dataclasses import dataclass
from typing import Any

from .api import fetch_subtitles_for_cid, fetch_video_info
from .auth import AuthConfig
from .exceptions import CliError, _require_requests
from .url_utils import BILIBILI_API_HEADERS, parse_parts_spec


DANMAKU_API_TEMPLATE = "https://api.bilibili.com/x/v1/dm/list.so?oid={cid}"
DANMAKU_LEGACY_TEMPLATE = "https://comment.bilibili.com/{cid}.xml"


@dataclass(frozen=True)
class DanmakuItem:
    start: float
    mode: int  # 1/2/3=scroll, 4=bottom, 5=top
    font_size: int
    rgb_color: int
    text: str


def _decode_danmaku_bytes(raw: bytes) -> str:
    if raw.lstrip().startswith(b"<?xml") or raw.lstrip().startswith(b"<i>"):
        return raw.decode("utf-8", errors="replace")
    # Bilibili list.so / comment.bilibili.com frequently returns raw deflate stream (-MAX_WBITS)
    for wbits in (-zlib.MAX_WBITS, zlib.MAX_WBITS | 32):
        try:
            return zlib.decompress(raw, wbits).decode("utf-8", errors="replace")
        except zlib.error:
            continue
    return raw.decode("utf-8", errors="replace")


def fetch_danmaku_xml(cid: int, auth: AuthConfig | None = None) -> str:
    """Download raw XML danmaku for a given Bilibili part CID."""
    if cid <= 0:
        raise CliError("Invalid CID for danmaku download.", code="invalid_cid")

    requests = _require_requests()
    jar = auth.load_cookie_jar() if auth else None
    last_exc: Exception | None = None

    for url in (DANMAKU_API_TEMPLATE.format(cid=cid), DANMAKU_LEGACY_TEMPLATE.format(cid=cid)):
        try:
            response = requests.get(url, headers=BILIBILI_API_HEADERS, cookies=jar, timeout=12)
            response.raise_for_status()
            xml_text = _decode_danmaku_bytes(response.content)
            if "<d " in xml_text or "<i>" in xml_text:
                return xml_text
        except requests.RequestException as exc:
            last_exc = exc

    raise CliError(f"Failed to fetch danmaku XML for cid={cid}: {last_exc}", code="danmaku_error")


def parse_danmaku_xml(xml_text: str) -> list[DanmakuItem]:
    """Parse Bilibili XML `<d p=\"...\">` tags into sorted DanmakuItem entries."""
    # Strip invalid XML 1.0 control characters occasionally present in user comments
    sanitized = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", "", xml_text)
    try:
        root = ET.fromstring(sanitized)
    except ET.ParseError as exc:
        raise CliError(f"Invalid danmaku XML payload: {exc}", code="danmaku_parse_error") from exc

    items: list[DanmakuItem] = []
    for elem in root.iter("d"):
        p_attr = elem.attrib.get("p", "")
        text = (elem.text or "").strip()
        if not p_attr or not text:
            continue
        fields = p_attr.split(",")
        if len(fields) < 4:
            continue
        try:
            start = max(0.0, float(fields[0]))
            mode = int(fields[1])
            font_size = int(fields[2])
            rgb_color = int(fields[3])
        except ValueError:
            continue
        if mode not in {1, 2, 3, 4, 5}:
            continue
        items.append(
            DanmakuItem(
                start=start,
                mode=mode,
                font_size=font_size,
                rgb_color=rgb_color,
                text=text,
            )
        )
    items.sort(key=lambda d: d.start)
    return items


def _format_ass_time(seconds: float) -> str:
    centiseconds = max(0, int(round(seconds * 100)))
    hours, rem = divmod(centiseconds, 360000)
    minutes, rem = divmod(rem, 6000)
    secs, cs = divmod(rem, 100)
    return f"{hours}:{minutes:02d}:{secs:02d}.{cs:02d}"


def _rgb_to_ass_bgr(rgb: int) -> str:
    r = (rgb >> 16) & 0xFF
    g = (rgb >> 8) & 0xFF
    b = rgb & 0xFF
    return f"&H{b:02X}{g:02X}{r:02X}&"


def _escape_ass_text(text: str) -> str:
    return (
        text.replace("\\", r"\\")
        .replace("{", r"\{")
        .replace("}", r"\}")
        .replace("\r\n", r"\N")
        .replace("\n", r"\N")
    )


def convert_danmaku_xml_to_ass(
    xml_text: str,
    *,
    title: str = "Bilibili Danmaku",
    width: int = 1920,
    height: int = 1080,
    font_name: str = "PingFang SC",
    font_size: int = 42,
    opacity: float = 0.80,
    scroll_duration: float = 12.0,
    fixed_duration: float = 5.0,
    display_area: float = 0.75,
) -> str:
    """Convert Bilibili XML danmaku into collision-managed ASS subtitle format."""
    items = parse_danmaku_xml(xml_text)
    alpha_byte = max(0, min(255, int(round((1.0 - max(0.05, min(1.0, opacity))) * 255))))
    alpha_hex = f"{alpha_byte:02X}"

    line_height = max(24, int(font_size * 1.22))
    usable_height = max(line_height, int(height * max(0.25, min(1.0, display_area))))
    max_tracks = max(1, usable_height // line_height)

    # Track collision state: for scrolling tracks store (prev_start, prev_speed, prev_right_exit_time)
    scroll_tracks: list[tuple[float, float, float]] = [(-1e9, 0.0, -1e9)] * max_tracks
    top_tracks: list[float] = [-1e9] * max_tracks
    bottom_tracks: list[float] = [-1e9] * max_tracks

    header = [
        "[Script Info]",
        f"Title: {title}",
        "ScriptType: v4.00+",
        "Collisions: Normal",
        f"PlayResX: {width}",
        f"PlayResY: {height}",
        "Timer: 100.0000",
        "WrapStyle: 2",
        "ScaledBorderAndShadow: yes",
        "",
        "[V4+ Styles]",
        "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, "
        "Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, "
        "Alignment, MarginL, MarginR, MarginV, Encoding",
        f"Style: Danmaku,{font_name},{font_size},&H{alpha_hex}FFFFFF,&H{alpha_hex}FFFFFF,"
        f"&H{alpha_hex}000000,&H{alpha_hex}000000,1,0,0,0,100,100,0,0,1,2.0,0.5,8,10,10,10,1",
        "",
        "[Events]",
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text",
    ]

    events: list[str] = []
    for item in items:
        est_width = max(font_size, int(len(item.text) * font_size * 0.92))
        color_override = "" if item.rgb_color == 0xFFFFFF else f"\\c{_rgb_to_ass_bgr(item.rgb_color)}"
        escaped = _escape_ass_text(item.text)

        if item.mode in {1, 2, 3}:
            speed = (width + est_width) / scroll_duration
            chosen_track: int | None = None
            for idx in range(max_tracks):
                prev_start, prev_speed, prev_tail_clear = scroll_tracks[idx]
                if item.start < prev_tail_clear:
                    continue
                # Ensure faster new danmaku won't catch up with previous slower danmaku before exit
                prev_end = prev_start + scroll_duration
                if speed > prev_speed and item.start < prev_end:
                    remaining = prev_end - item.start
                    prev_left_at_now = width - prev_speed * (item.start - prev_start)
                    if prev_left_at_now < speed * remaining - width:
                        continue
                chosen_track = idx
                break

            if chosen_track is None:
                continue  # Drop excessive danmaku when screen is completely saturated

            tail_clear_time = item.start + (est_width + 24) / speed
            scroll_tracks[chosen_track] = (item.start, speed, tail_clear_time)
            y = chosen_track * line_height + 10
            x_start = width + est_width // 2
            x_end = -(est_width // 2)
            start_ts = _format_ass_time(item.start)
            end_ts = _format_ass_time(item.start + scroll_duration)
            events.append(
                f"Dialogue: 0,{start_ts},{end_ts},Danmaku,,0,0,0,,"
                f"{{\\move({x_start},{y},{x_end},{y}){color_override}}}{escaped}"
            )
        elif item.mode == 5:
            chosen_track = next((i for i, free_at in enumerate(top_tracks) if item.start >= free_at), None)
            if chosen_track is None:
                continue
            top_tracks[chosen_track] = item.start + fixed_duration
            y = chosen_track * line_height + 10
            start_ts = _format_ass_time(item.start)
            end_ts = _format_ass_time(item.start + fixed_duration)
            events.append(
                f"Dialogue: 1,{start_ts},{end_ts},Danmaku,,0,0,0,,"
                f"{{\\an8\\pos({width // 2},{y}){color_override}}}{escaped}"
            )
        elif item.mode == 4:
            chosen_track = next((i for i, free_at in enumerate(bottom_tracks) if item.start >= free_at), None)
            if chosen_track is None:
                continue
            bottom_tracks[chosen_track] = item.start + fixed_duration
            y = height - chosen_track * line_height - 16
            start_ts = _format_ass_time(item.start)
            end_ts = _format_ass_time(item.start + fixed_duration)
            events.append(
                f"Dialogue: 1,{start_ts},{end_ts},Danmaku,,0,0,0,,"
                f"{{\\an2\\pos({width // 2},{y}){color_override}}}{escaped}"
            )

    return "\n".join([*header, *events]) + "\n"


def _format_srt_time(seconds: float) -> str:
    millis = max(0, int(round(seconds * 1000)))
    hours, rem = divmod(millis, 3600000)
    minutes, rem = divmod(rem, 60000)
    secs, ms = divmod(rem, 1000)
    return f"{hours:02d}:{minutes:02d}:{secs:02d},{ms:03d}"


def convert_bilibili_subtitle_json_to_srt(sub_json: dict[str, Any]) -> str:
    """Convert Bilibili JSON subtitle (`body: [{from, to, content}]`) into standard .srt."""
    body = sub_json.get("body") or []
    blocks: list[str] = []
    for idx, item in enumerate(body, start=1):
        content = str(item.get("content") or "").strip()
        if not content:
            continue
        start_s = float(item.get("from") or 0.0)
        end_s = max(start_s + 0.1, float(item.get("to") or (start_s + 1.5)))
        blocks.append(f"{idx}\n{_format_srt_time(start_s)} --> {_format_srt_time(end_s)}\n{content}")
    return "\n\n".join(blocks) + ("\n" if blocks else "")


def sanitize_filename(name: str, max_len: int = 110) -> str:
    cleaned = re.sub(r'[\\/:*?"<>|\r\n\t]+', "_", name).strip(" ._")
    return (cleaned[:max_len] or "bilibili_media").strip()


def _select_target_pages(
    info: dict[str, Any],
    *,
    all_parts: bool = False,
    parts_spec: str | None = None,
) -> list[dict[str, Any]]:
    pages = info.get("pages") or []
    if not pages:
        return [
            {
                "page": 1,
                "cid": int(info.get("cid") or 0),
                "title": info.get("title", ""),
            }
        ]
    if parts_spec:
        wanted = set(parse_parts_spec(parts_spec, max_page=len(pages)))
        selected = [p for p in pages if p["page"] in wanted]
        return selected or [pages[0]]
    if all_parts:
        return pages
    selected_idx = int(info.get("selected_page") or 1)
    for p in pages:
        if p["page"] == selected_idx:
            return [p]
    return [pages[0]]


def export_video_danmaku(
    url: str,
    output_dir: str,
    *,
    danmaku_format: str = "ass",  # "ass" | "xml" | "both"
    all_parts: bool = False,
    parts_spec: str | None = None,
    auth: AuthConfig | None = None,
    info: dict[str, Any] | None = None,
) -> list[str]:
    """Download and convert danmaku (ASS and/or XML) for selected parts of a Bilibili video."""
    os.makedirs(output_dir, exist_ok=True)
    video_info = info or fetch_video_info(url, auth=auth)
    targets = _select_target_pages(video_info, all_parts=all_parts, parts_spec=parts_spec)
    multi = (video_info.get("page_count") or 1) > 1
    bvid_or_aid = video_info.get("bvid") or f"av{video_info.get('aid', '')}"
    base_title = sanitize_filename(video_info.get("title") or bvid_or_aid, max_len=85)

    written: list[str] = []
    for part in targets:
        cid = int(part.get("cid") or 0)
        if cid <= 0:
            continue
        xml_text = fetch_danmaku_xml(cid, auth=auth)
        if multi:
            part_name = sanitize_filename(part.get("title") or f"P{part['page']}", max_len=45)
            stem = f"{base_title} p{part['page']:02d} {part_name} [{bvid_or_aid}_p{part['page']}]"
        else:
            stem = f"{base_title} [{bvid_or_aid}]"

        if danmaku_format in {"xml", "both"}:
            xml_path = os.path.join(output_dir, f"{stem}.danmaku.xml")
            with open(xml_path, "w", encoding="utf-8") as handle:
                handle.write(xml_text)
            written.append(xml_path)

        if danmaku_format in {"ass", "both"}:
            ass_text = convert_danmaku_xml_to_ass(xml_text, title=stem)
            ass_path = os.path.join(output_dir, f"{stem}.ass")
            with open(ass_path, "w", encoding="utf-8") as handle:
                handle.write(ass_text)
            written.append(ass_path)

    return written


def export_video_subtitles(
    url: str,
    output_dir: str,
    *,
    all_parts: bool = False,
    parts_spec: str | None = None,
    auth: AuthConfig | None = None,
    info: dict[str, Any] | None = None,
) -> list[str]:
    """Download Bilibili CC / AI subtitles as standard .srt files."""
    requests = _require_requests()
    os.makedirs(output_dir, exist_ok=True)
    video_info = info or fetch_video_info(url, auth=auth)
    targets = _select_target_pages(video_info, all_parts=all_parts, parts_spec=parts_spec)
    multi = (video_info.get("page_count") or 1) > 1
    bvid = video_info.get("bvid", "")
    aid = int(video_info.get("aid") or 0)
    id_tag = bvid or f"av{aid}"
    base_title = sanitize_filename(video_info.get("title") or id_tag, max_len=85)

    written: list[str] = []
    for part in targets:
        cid = int(part.get("cid") or 0)
        tracks = fetch_subtitles_for_cid(bvid=bvid, aid=aid, cid=cid, auth=auth)
        for track in tracks:
            sub_url = track.get("subtitle_url", "")
            if not sub_url:
                continue
            try:
                resp = requests.get(sub_url, headers=BILIBILI_API_HEADERS, timeout=10)
                resp.raise_for_status()
                srt_text = convert_bilibili_subtitle_json_to_srt(resp.json())
            except (requests.RequestException, ValueError):
                continue
            if not srt_text.strip():
                continue
            lan = sanitize_filename(track.get("lan") or "zh-CN", max_len=20)
            if multi:
                part_name = sanitize_filename(part.get("title") or f"P{part['page']}", max_len=45)
                stem = f"{base_title} p{part['page']:02d} {part_name} [{id_tag}_p{part['page']}]"
            else:
                stem = f"{base_title} [{id_tag}]"
            srt_path = os.path.join(output_dir, f"{stem}.{lan}.srt")
            with open(srt_path, "w", encoding="utf-8") as handle:
                handle.write(srt_text)
            written.append(srt_path)

    return written
