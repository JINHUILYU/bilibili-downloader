"""Exceptions and lazy dependency loaders."""

from __future__ import annotations


class CliError(RuntimeError):
    """Expected runtime error caused by invalid input, network, or dependency issues."""

    def __init__(self, message: str, *, code: str = "cli_error", hint: str | None = None) -> None:
        super().__init__(message)
        self.code = code
        self.hint = hint


def _require_requests():
    try:
        import requests

        return requests
    except ImportError as exc:
        raise CliError(
            "Missing dependency: requests. Run `pip install -r requirements.txt`.",
            code="missing_dependency",
            hint="请运行 `uv pip install -r requirements.txt` 安装依赖。",
        ) from exc


def _require_yt_dlp():
    try:
        from yt_dlp import YoutubeDL
        from yt_dlp.utils import DownloadError

        return YoutubeDL, DownloadError
    except ImportError as exc:
        raise CliError(
            "Missing dependency: yt-dlp. Run `pip install -r requirements.txt`.",
            code="missing_dependency",
            hint="请运行 `uv pip install -r requirements.txt` 安装依赖。",
        ) from exc
