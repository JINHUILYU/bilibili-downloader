"""Bilibili URL sanitization, share-text extraction, short-link resolution, and part parsing."""

from __future__ import annotations

import re
from dataclasses import dataclass
from urllib.parse import parse_qs, urlencode, urlparse, urlunparse

from .exceptions import CliError, _require_requests


SHORT_LINK_HOSTS = {
    "b23.tv",
    "www.b23.tv",
    "bili2233.cn",
    "www.bili2233.cn",
}

ALLOWED_VIDEO_HOSTS = {
    "www.bilibili.com",
    "bilibili.com",
    "m.bilibili.com",
    "live.bilibili.com",
    "space.bilibili.com",
    *SHORT_LINK_HOSTS,
}

BILIBILI_API_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        "AppleWebKit/537.36 (KHTML, like Gecko) "
        "Chrome/131.0.0.0 Safari/537.36"
    ),
    "Referer": "https://www.bilibili.com/",
    "Origin": "https://www.bilibili.com",
    "Accept": "application/json, text/plain, */*",
    "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
}

_REDIRECT_CACHE: dict[str, str] = {}

_EMBEDDED_URL_RE = re.compile(r"(https?://[^\s\"'<>【】\[\]()（）]+)", flags=re.IGNORECASE)
_BARE_BV_RE = re.compile(r"^(BV[0-9A-Za-z]{10})(?:\?p=(\d+))?$")
_BARE_AV_RE = re.compile(r"^av(\d+)(?:\?p=(\d+))?$", flags=re.IGNORECASE)
_BARE_EP_RE = re.compile(r"^ep(\d+)$", flags=re.IGNORECASE)
_BARE_SS_RE = re.compile(r"^ss(\d+)$", flags=re.IGNORECASE)


@dataclass
class VideoId:
    kind: str  # "bvid" | "aid" | "ep_id" | "season_id"
    value: str


def _sanitize_input_url(url: str) -> str:
    """Clean shell-escaped links, extract URLs from Bilibili share text, or expand bare BV/av/ep/ss IDs."""
    stripped = url.strip()
    if not stripped:
        raise CliError("Empty URL. Please provide a Bilibili link or BV ID.", code="invalid_url")

    # Unescape pasted zsh/bash-escaped characters like \? \& \= \/ \:
    unescaped = re.sub(r"\\([?&=/:#])", r"\1", stripped)

    # Expand bare IDs like "BV1xx411c7mD", "av170001", "ep12345", "ss12345"
    bv_bare = _BARE_BV_RE.match(unescaped)
    if bv_bare:
        suffix = f"?p={bv_bare.group(2)}" if bv_bare.group(2) else ""
        return f"https://www.bilibili.com/video/{bv_bare.group(1)}{suffix}"

    av_bare = _BARE_AV_RE.match(unescaped)
    if av_bare:
        suffix = f"?p={av_bare.group(2)}" if av_bare.group(2) else ""
        return f"https://www.bilibili.com/video/av{av_bare.group(1)}{suffix}"

    ep_bare = _BARE_EP_RE.match(unescaped)
    if ep_bare:
        return f"https://www.bilibili.com/bangumi/play/ep{ep_bare.group(1)}"

    ss_bare = _BARE_SS_RE.match(unescaped)
    if ss_bare:
        return f"https://www.bilibili.com/bangumi/play/ss{ss_bare.group(1)}"

    # Extract embedded http(s) URL from mobile/desktop share text, e.g. "【标题】 https://b23.tv/abc123"
    if not unescaped.lower().startswith(("http://", "https://")):
        url_match = _EMBEDDED_URL_RE.search(unescaped)
        if url_match:
            candidate = url_match.group(1).rstrip(".,;!?，。；！？、")
            return candidate
    else:
        # Also handle trailing share text pasted right after an http(s) URL separated by whitespace
        url_match = _EMBEDDED_URL_RE.match(unescaped)
        if url_match:
            return url_match.group(1).rstrip(".,;!?，。；！？、")

    return unescaped


def _hostname_of(url: str) -> str:
    try:
        return (urlparse(url).hostname or "").lower()
    except ValueError:
        return ""


def resolve_redirect(url: str) -> str:
    """Resolve short links (b23.tv / bili2233.cn) with proper headers and caching.

    Avoids redundant network round-trips for URLs already on bilibili.com.
    """
    host = _hostname_of(url)
    if host not in SHORT_LINK_HOSTS:
        return url

    if url in _REDIRECT_CACHE:
        return _REDIRECT_CACHE[url]

    requests = _require_requests()
    try:
        with requests.get(
            url,
            headers=BILIBILI_API_HEADERS,
            timeout=10,
            allow_redirects=True,
            stream=True,
        ) as response:
            resolved = response.url or url
            if resolved != url:
                _REDIRECT_CACHE[url] = resolved
            return resolved
    except requests.RequestException:
        return url


def _validate_video_url(url: str) -> str:
    """Validate and normalize a Bilibili URL (supporting mobile, short links, share text, and bare IDs)."""
    sanitized = _sanitize_input_url(url)
    normalized = resolve_redirect(sanitized)
    parsed = urlparse(normalized)
    host = (parsed.hostname or "").lower()
    if parsed.scheme not in {"http", "https"} or host not in ALLOWED_VIDEO_HOSTS:
        raise CliError(
            "Invalid Bilibili URL. Please provide a bilibili.com or b23.tv link.",
            code="invalid_url",
            hint="请输入有效的 bilibili.com / b23.tv 链接、分享口令或 BV 号。",
        )

    # Normalize m.bilibili.com mobile URLs to www.bilibili.com for consistent downstream behavior
    if host == "m.bilibili.com":
        normalized = urlunparse(parsed._replace(netloc="www.bilibili.com"))
    return normalized


def extract_video_id(url: str) -> VideoId:
    """Extract BV, av, ep, or ss id from any supported Bilibili URL or ID."""
    normalized = _validate_video_url(url)

    bv_match = re.search(r"(BV[0-9A-Za-z]{10})", normalized)
    if bv_match:
        return VideoId(kind="bvid", value=bv_match.group(1))

    av_match = re.search(r"(?:^|/|\b)av(\d+)", normalized, flags=re.IGNORECASE)
    if av_match:
        return VideoId(kind="aid", value=av_match.group(1))

    ep_match = re.search(r"(?:^|/|\b)ep(\d+)", normalized, flags=re.IGNORECASE)
    if ep_match:
        return VideoId(kind="ep_id", value=ep_match.group(1))

    ss_match = re.search(r"(?:^|/|\b)ss(\d+)", normalized, flags=re.IGNORECASE)
    if ss_match:
        return VideoId(kind="season_id", value=ss_match.group(1))

    parsed = urlparse(normalized)
    query = parse_qs(parsed.query)
    if "bvid" in query and query["bvid"]:
        return VideoId(kind="bvid", value=query["bvid"][0])
    if "aid" in query and query["aid"]:
        return VideoId(kind="aid", value=query["aid"][0])

    raise CliError(
        "Cannot parse BV/av/ep/ss from URL. Please provide a valid Bilibili video URL.",
        code="unsupported_bilibili_url",
        hint="未能从链接中解析出 BV / av / ep / ss 编号，请确认链接指向具体视频或番剧页面。",
    )


def extract_page_number(url: str) -> int:
    """Return 1-based `?p=N` episode index from URL (defaults to 1)."""
    try:
        normalized = _sanitize_input_url(url)
        query = parse_qs(urlparse(normalized).query)
        raw_p = query.get("p", ["1"])[0]
        page = int(raw_p)
        return page if page >= 1 else 1
    except (ValueError, CliError):
        return 1


def strip_page_param(url: str) -> str:
    """Remove `?p=N` from a Bilibili URL so yt-dlp treats multi-part videos as a playlist."""
    parsed = urlparse(url)
    if not parsed.query:
        return url
    query = parse_qs(parsed.query, keep_blank_values=True)
    if "p" not in query:
        return url
    query.pop("p", None)
    new_query = urlencode(query, doseq=True)
    return urlunparse(parsed._replace(query=new_query))


def parse_parts_spec(spec: str, max_page: int | None = None) -> list[int]:
    """Parse episode selection strings like '1,3,5-8' into sorted unique 1-based page numbers."""
    cleaned = spec.strip()
    if not cleaned:
        raise CliError("Empty parts specification.", code="invalid_parts")

    pages: set[int] = set()
    for token in cleaned.split(","):
        part = token.strip()
        if not part:
            continue
        if "-" in part:
            bounds = part.split("-", 1)
            try:
                start = int(bounds[0].strip())
                end = int(bounds[1].strip())
            except ValueError as exc:
                raise CliError(f"Invalid parts range: `{part}`", code="invalid_parts") from exc
            if start < 1 or end < start:
                raise CliError(f"Invalid parts range: `{part}` (must satisfy 1 <= start <= end)", code="invalid_parts")
            for idx in range(start, end + 1):
                if max_page is None or idx <= max_page:
                    pages.add(idx)
        else:
            try:
                idx = int(part)
            except ValueError as exc:
                raise CliError(f"Invalid part number: `{part}`", code="invalid_parts") from exc
            if idx < 1:
                raise CliError(f"Part number must be >= 1, got `{idx}`", code="invalid_parts")
            if max_page is None or idx <= max_page:
                pages.add(idx)

    if not pages:
        raise CliError(f"No valid parts matched `{spec}`.", code="invalid_parts")
    return sorted(pages)


def normalize_parts_spec(spec: str, max_page: int | None = None) -> str:
    """Validate and normalize a parts selector into compact yt-dlp playlist_items syntax."""
    pages = parse_parts_spec(spec, max_page=max_page)
    ranges: list[str] = []
    start = prev = pages[0]
    for page in pages[1:]:
        if page == prev + 1:
            prev = page
        else:
            ranges.append(f"{start}-{prev}" if start != prev else f"{start}")
            start = prev = page
    ranges.append(f"{start}-{prev}" if start != prev else f"{start}")
    return ",".join(ranges)
