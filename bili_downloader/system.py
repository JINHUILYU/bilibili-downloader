"""macOS / POSIX system discovery utilities (FFmpeg, App Support paths, diagnostics)."""

from __future__ import annotations

import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any


COMMON_MAC_BIN_DIRS = (
    "/opt/homebrew/bin",
    "/usr/local/bin",
    "/opt/local/bin",
    str(Path.home() / ".local" / "bin"),
    str(Path.home() / "miniconda3" / "bin"),
    str(Path.home() / "anaconda3" / "bin"),
)


def get_app_support_dir() -> str:
    """Return platform-appropriate application data directory."""
    override = os.environ.get("BILI_APP_SUPPORT_DIR")
    if override:
        os.makedirs(override, exist_ok=True)
        return override

    if sys.platform == "darwin":
        base = Path.home() / "Library" / "Application Support" / "BiliDownloader"
    else:
        xdg = os.environ.get("XDG_CONFIG_HOME")
        base = (Path(xdg) if xdg else Path.home() / ".config") / "bili-downloader"
    base.mkdir(parents=True, exist_ok=True)
    return str(base)


def get_default_cookie_file() -> str:
    """Return path to the saved Netscape cookies.txt managed by QR login."""
    return str(Path(get_app_support_dir()) / "cookies.txt")


def _candidate_binary_paths(binary_name: str) -> list[str]:
    candidates: list[str] = []

    env_key = f"BILI_{binary_name.upper()}_PATH"
    env_val = os.environ.get(env_key)
    if env_val:
        candidates.append(env_val)

    # Check bundled binary inside macOS .app Contents/Resources/bin or PyInstaller bundle
    exe_path = Path(sys.executable).resolve()
    candidates.append(str(exe_path.parent / binary_name))
    candidates.append(str(exe_path.parent / "bin" / binary_name))
    for parent in exe_path.parents:
        if parent.name == "Resources":
            candidates.append(str(parent / "bin" / binary_name))
            break

    which_hit = shutil.which(binary_name)
    if which_hit:
        candidates.append(which_hit)

    for directory in COMMON_MAC_BIN_DIRS:
        candidates.append(os.path.join(directory, binary_name))

    return candidates


def find_binary(binary_name: str) -> str | None:
    """Find an executable binary across bundled resources, PATH, and standard macOS paths."""
    for candidate in _candidate_binary_paths(binary_name):
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return None


def find_ffmpeg() -> str | None:
    return find_binary("ffmpeg")


def find_ffprobe() -> str | None:
    return find_binary("ffprobe")


def ensure_ffmpeg_in_path() -> str | None:
    """Locate ffmpeg and ensure its parent directory is present in os.environ['PATH']."""
    ffmpeg_path = find_ffmpeg()
    if not ffmpeg_path:
        return None
    ffmpeg_dir = os.path.dirname(ffmpeg_path)
    current_path = os.environ.get("PATH", "")
    path_parts = current_path.split(os.pathsep) if current_path else []
    if ffmpeg_dir not in path_parts:
        os.environ["PATH"] = os.pathsep.join([ffmpeg_dir, *path_parts])
    return ffmpeg_path


def _read_ffmpeg_version(ffmpeg_path: str | None) -> str | None:
    if not ffmpeg_path:
        return None
    try:
        proc = subprocess.run(
            [ffmpeg_path, "-version"],
            capture_output=True,
            text=True,
            timeout=3,
            check=False,
        )
        first_line = (proc.stdout or "").splitlines()
        return first_line[0].strip() if first_line else None
    except OSError:
        return None


def doctor_report() -> dict[str, Any]:
    """Return environment diagnostics for CLI `doctor` and macOS app Settings."""
    from . import __version__

    ffmpeg_path = ensure_ffmpeg_in_path()
    ffprobe_path = find_ffprobe()
    cookie_file = get_default_cookie_file()
    has_saved_cookies = os.path.isfile(cookie_file) and os.path.getsize(cookie_file) > 0

    yt_dlp_version: str | None = None
    try:
        import yt_dlp.version

        yt_dlp_version = getattr(yt_dlp.version, "__version__", None)
    except ImportError:
        yt_dlp_version = None

    return {
        "app_version": __version__,
        "python_version": platform.python_version(),
        "platform": platform.platform(),
        "arch": platform.machine(),
        "yt_dlp_installed": yt_dlp_version is not None,
        "yt_dlp_version": yt_dlp_version,
        "ffmpeg_installed": ffmpeg_path is not None,
        "ffmpeg_path": ffmpeg_path,
        "ffmpeg_version": _read_ffmpeg_version(ffmpeg_path),
        "ffprobe_installed": ffprobe_path is not None,
        "ffprobe_path": ffprobe_path,
        "app_support_dir": get_app_support_dir(),
        "cookie_file": cookie_file,
        "has_saved_cookies": has_saved_cookies,
    }
