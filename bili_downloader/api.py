"""Bilibili metadata API client supporting UGC videos (BV/av) and PGC Bangumi (ep/ss)."""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Any

from .auth import AuthConfig
from .exceptions import CliError, _require_requests
from .url_utils import BILIBILI_API_HEADERS, VideoId, _validate_video_url, extract_page_number, extract_video_id


VIEW_API = "https://api.bilibili.com/x/web-interface/view"
PGC_SEASON_API = "https://api.bilibili.com/pgc/view/web/season"
PLAYER_V2_API = "https://api.bilibili.com/x/player/v2"


def _ensure_https(url: str) -> str:
    if not url:
        return ""
    if url.startswith("http://"):
        return "https://" + url[len("http://") :]
    if url.startswith("//"):
        return "https:" + url
    return url


def format_duration(seconds: int | float | None) -> str:
    if not seconds or seconds < 0:
        return "00:00"
    total = int(seconds)
    hours, rem = divmod(total, 3600)
    minutes, secs = divmod(rem, 60)
    if hours > 0:
        return f"{hours:02d}:{minutes:02d}:{secs:02d}"
    return f"{minutes:02d}:{secs:02d}"


def format_timestamp(ts: int | None) -> str:
    if not ts:
        return ""
    try:
        return datetime.fromtimestamp(int(ts), tz=timezone.utc).astimezone().strftime("%Y-%m-%d %H:%M")
    except (ValueError, OSError, OverflowError):
        return ""


def _api_get_json(
    api_url: str,
    params: dict[str, Any],
    api_name: str,
    auth: AuthConfig | None = None,
) -> dict[str, Any]:
    requests = _require_requests()
    jar = auth.load_cookie_jar() if auth else None
    try:
        response = requests.get(
            api_url,
            params=params,
            headers=BILIBILI_API_HEADERS,
            cookies=jar,
            timeout=12,
        )
        if response.status_code == 412:
            raise CliError(
                f"{api_name} triggered HTTP 412 anti-scraping protection. "
                "Please sign in via QR code or pass `--cookies-from-browser`.",
                code="http_412",
                hint="遇到 B 站 412 风控拦截，请在「账号与设置」中扫码登录或启用浏览器 Cookie。",
            )
        response.raise_for_status()
        return response.json()
    except CliError:
        raise
    except requests.RequestException as exc:
        raise CliError(
            f"{api_name} request failed: {exc}",
            code="network_error",
            hint="网络请求失败，请检查网络连接或稍后重试。",
        ) from exc
    except ValueError as exc:
        raise CliError(f"{api_name} returned invalid JSON.", code="api_error") from exc


def fetch_subtitles_for_cid(
    *,
    bvid: str = "",
    aid: int = 0,
    cid: int,
    auth: AuthConfig | None = None,
) -> list[dict[str, Any]]:
    """Query available CC / AI subtitle tracks for a specific video part CID."""
    if not cid or (not bvid and not aid):
        return []
    params: dict[str, Any] = {"cid": cid}
    if bvid:
        params["bvid"] = bvid
    else:
        params["aid"] = aid
    try:
        payload = _api_get_json(PLAYER_V2_API, params=params, api_name="Bilibili player API", auth=auth)
    except CliError:
        return []

    if payload.get("code") != 0:
        return []
    sub_root = ((payload.get("data") or {}).get("subtitle") or {}).get("subtitles") or []
    tracks: list[dict[str, Any]] = []
    for item in sub_root:
        sub_url = _ensure_https(item.get("subtitle_url", ""))
        if not sub_url:
            continue
        tracks.append(
            {
                "lan": item.get("lan", ""),
                "lan_doc": item.get("lan_doc", ""),
                "subtitle_url": sub_url,
                "ai_type": item.get("ai_type", 0),
            }
        )
    return tracks


def _fetch_ugc_video_info(
    normalized_url: str,
    video_id: VideoId,
    auth: AuthConfig | None = None,
    include_subtitles: bool = False,
) -> dict[str, Any]:
    params = {video_id.kind: video_id.value}
    payload = _api_get_json(VIEW_API, params=params, api_name="Bilibili view API", auth=auth)
    if payload.get("code") != 0:
        raise CliError(
            f"Bilibili view API error: {payload.get('message', 'unknown error')}",
            code="api_error",
        )

    data = payload.get("data") or {}
    stat = data.get("stat") or {}
    owner = data.get("owner") or {}
    raw_pages = data.get("pages") or []
    selected_page = extract_page_number(normalized_url)

    pages: list[dict[str, Any]] = []
    for idx, p in enumerate(raw_pages, start=1):
        page_num = int(p.get("page") or idx)
        dur = int(p.get("duration") or 0)
        part_title = (p.get("part") or "").strip() or f"P{page_num}"
        pages.append(
            {
                "page": page_num,
                "cid": int(p.get("cid") or 0),
                "title": part_title,
                "duration": dur,
                "duration_text": format_duration(dur),
            }
        )

    bvid = data.get("bvid", "")
    aid = int(data.get("aid") or 0)
    cid = int(data.get("cid") or (pages[0]["cid"] if pages else 0))
    if pages and 1 <= selected_page <= len(pages):
        active_cid = pages[selected_page - 1]["cid"]
    else:
        selected_page = 1
        active_cid = cid

    duration = int(data.get("duration") or 0)
    pubdate = int(data.get("pubdate") or 0)
    subtitles = (
        fetch_subtitles_for_cid(bvid=bvid, aid=aid, cid=active_cid, auth=auth)
        if include_subtitles and active_cid
        else []
    )

    canonical_url = f"https://www.bilibili.com/video/{bvid}" if bvid else normalized_url
    return {
        "title": data.get("title", ""),
        "description": data.get("desc", ""),
        "play_count": int(stat.get("view") or 0),
        "danmaku_count": int(stat.get("danmaku") or 0),
        "bvid": bvid,
        "aid": aid,
        "cid": active_cid,
        "url": canonical_url,
        "input_url": normalized_url,
        "cover_url": _ensure_https(data.get("pic", "")),
        "duration": duration,
        "duration_text": format_duration(duration),
        "pubdate": pubdate,
        "pubdate_text": format_timestamp(pubdate),
        "is_bangumi": False,
        "owner": {
            "name": owner.get("name", ""),
            "mid": int(owner.get("mid") or 0),
            "face": _ensure_https(owner.get("face", "")),
        },
        "stat": {
            "view": int(stat.get("view") or 0),
            "danmaku": int(stat.get("danmaku") or 0),
            "reply": int(stat.get("reply") or 0),
            "favorite": int(stat.get("favorite") or 0),
            "coin": int(stat.get("coin") or 0),
            "share": int(stat.get("share") or 0),
            "like": int(stat.get("like") or 0),
        },
        "selected_page": selected_page,
        "page_count": len(pages) or 1,
        "pages": pages,
        "subtitles": subtitles,
    }


def _fetch_pgc_bangumi_info(
    normalized_url: str,
    video_id: VideoId,
    auth: AuthConfig | None = None,
) -> dict[str, Any]:
    params = {video_id.kind: video_id.value}
    payload = _api_get_json(PGC_SEASON_API, params=params, api_name="Bilibili bangumi API", auth=auth)
    if payload.get("code") != 0:
        raise CliError(
            f"Bilibili bangumi API error: {payload.get('message', 'unknown error')}",
            code="api_error",
        )

    result = payload.get("result") or {}
    stat = result.get("stat") or {}
    episodes = result.get("episodes") or []
    pages: list[dict[str, Any]] = []
    selected_page = 1
    active_cid = 0
    active_bvid = ""
    active_aid = 0

    for idx, ep in enumerate(episodes, start=1):
        dur_ms = int(ep.get("duration") or 0)
        dur = dur_ms // 1000 if dur_ms > 10000 else dur_ms
        ep_title = " ".join(filter(None, [str(ep.get("title") or "").strip(), str(ep.get("long_title") or "").strip()]))
        ep_id = str(ep.get("id") or "")
        ep_cid = int(ep.get("cid") or 0)
        pages.append(
            {
                "page": idx,
                "cid": ep_cid,
                "ep_id": ep_id,
                "bvid": ep.get("bvid", ""),
                "title": ep_title or f"EP{idx}",
                "duration": dur,
                "duration_text": format_duration(dur),
            }
        )
        if video_id.kind == "ep_id" and ep_id == video_id.value:
            selected_page = idx
            active_cid = ep_cid
            active_bvid = ep.get("bvid", "")
            active_aid = int(ep.get("aid") or 0)

    if not active_cid and pages:
        active_cid = pages[0]["cid"]
        active_bvid = pages[0].get("bvid", "")

    total_duration = sum(p["duration"] for p in pages)
    up_info = result.get("up_info") or {}
    return {
        "title": result.get("season_title") or result.get("title", ""),
        "description": result.get("evaluate", ""),
        "play_count": int(stat.get("views") or 0),
        "danmaku_count": int(stat.get("danmakus") or 0),
        "bvid": active_bvid,
        "aid": active_aid,
        "cid": active_cid,
        "url": result.get("link") or normalized_url,
        "input_url": normalized_url,
        "cover_url": _ensure_https(result.get("horizontal_cover_169") or result.get("cover", "")),
        "duration": total_duration,
        "duration_text": format_duration(total_duration),
        "pubdate": 0,
        "pubdate_text": (result.get("publish") or {}).get("pub_time", ""),
        "is_bangumi": True,
        "owner": {
            "name": up_info.get("uname") or "哔哩哔哩番剧",
            "mid": int(up_info.get("mid") or 0),
            "face": _ensure_https(up_info.get("avatar", "")),
        },
        "stat": {
            "view": int(stat.get("views") or 0),
            "danmaku": int(stat.get("danmakus") or 0),
            "reply": int(stat.get("reply") or 0),
            "favorite": int(stat.get("favorites") or 0),
            "coin": int(stat.get("coins") or 0),
            "share": int(stat.get("share") or 0),
            "like": int(stat.get("likes") or 0),
        },
        "selected_page": selected_page,
        "page_count": len(pages) or 1,
        "pages": pages,
        "subtitles": [],
    }


def fetch_video_info(
    url: str,
    *,
    auth: AuthConfig | None = None,
    include_subtitles: bool = False,
) -> dict[str, Any]:
    """Fetch rich metadata (title, stats, UP owner, cover, multi-part episodes, optional subtitles)."""
    normalized = _validate_video_url(url)
    video_id = extract_video_id(normalized)
    if video_id.kind in {"ep_id", "season_id"}:
        return _fetch_pgc_bangumi_info(normalized, video_id, auth=auth)
    return _fetch_ugc_video_info(
        normalized,
        video_id,
        auth=auth,
        include_subtitles=include_subtitles,
    )


def fetch_basic_video_info(url: str) -> dict[str, Any]:
    """Backward-compatible wrapper returning video info dict."""
    return fetch_video_info(url)
