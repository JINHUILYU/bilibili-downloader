# CLAUDE.md

This file provides guidance to coding agents when working with code in this repository.

## Commands

```bash
# Install Python dependencies (uses uv)
uv venv && source .venv/bin/activate && uv pip install -r requirements.txt

# Run all Python unit tests
python3 -m unittest discover -s tests -p "test_*.py" -v

# Run CLI diagnostics
python3 bili_cli.py doctor

# Build native SwiftUI macOS binary only
cd macos && swift build -c release

# Build standalone signed BiliDownloader.app + .dmg + .zip
bash scripts/build_macos_app.sh
```

## Architecture

1. **Core Python Engine (`bili_downloader/`)**:
   - `url_utils.py`: Sanitizes shell escapes (`\?`, `\&`, `\=`), extracts URLs from Bilibili share text, expands bare `BV`/`av`/`ep`/`ss` IDs, resolves short links (`b23.tv`, `bili2233.cn`) with headers and caching (skipping redundant HTTP requests on direct `bilibili.com` URLs), and parses `--parts "1,3,5-8"`.
   - `api.py`: Queries UGC (`x/web-interface/view`), PGC Bangumi (`pgc/view/web/season`), and subtitle tracks (`x/player/v2`).
   - `auth.py`: Supports Bilibili Web QR Code login (`cookies.txt` saved at `0600` in `~/Library/Application Support/BiliDownloader/cookies.txt`), `--cookies`, and `--cookies-from-browser`.
   - `danmaku.py`: Downloads raw/deflated XML danmaku and converts to collision-managed `.ass` scrolling subtitles; converts JSON subtitles to `.srt`.
   - `exporter.py`: Unified `export_media(ExportRequest)` handling `video`, `audio`, `video_only`, `danmaku`, `cover`, `subtitle`, and `metadata` modes with descending quality/codec fallback selectors and `--progress-json` JSON-Lines streaming.
   - `system.py`: Discovers `ffmpeg`/`ffprobe` across bundled resources, `/opt/homebrew/bin`, `/usr/local/bin`, and `PATH`.
2. **CLI & IPC Entry (`bili_cli.py`)**:
   - Subcommands: `info`, `download-video`, `download-audio`, `export`, `auth`, `doctor`.
   - Preserves backward-compatible public symbols and exit codes (`CliError` -> `2`, `KeyboardInterrupt` -> `130`).
3. **Native macOS Desktop App (`macos/`)**:
   - SwiftUI macOS 14+ application (`BiliDownloader.app`) communicating with bundled `Contents/Resources/engine/bili-engine/bili-engine` (or `.venv` in dev mode) via `EngineBridge.swift`.
   - Packaged and ad-hoc signed via `scripts/build_macos_app.sh` with CoreGraphics-generated `AppIcon.icns` (`scripts/generate_app_icon.swift`).

## Key Conventions

- Keep `requests` and `yt_dlp` lazily imported via `_require_requests()` / `_require_yt_dlp()` in `bili_downloader/exceptions.py`.
- Raise `CliError` (with optional `code` and `hint`) for expected user/network/dependency errors.
- Avoid `@State` macro dependencies in `macos/` views when `@Published` view-model state suffices so builds succeed under both Xcode and standalone CommandLineTools.
- Keep build/runtime outputs (`downloads/`, `dist/`, `build/`, `macos/.build/`, `.venv/`) untracked in `.gitignore`.
