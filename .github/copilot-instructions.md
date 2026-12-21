# Copilot Instructions for `bilibili-downloader`

## Build, test, and packaging commands

```bash
# Setup Python venv & install dependencies
uv venv && source .venv/bin/activate && uv pip install -r requirements.txt

# Run full Python test suite
python3 -m unittest discover -s tests -p "test_*.py" -v

# Build native SwiftUI macOS executable
cd macos && swift build -c release

# Build complete standalone BiliDownloader.app + DMG + ZIP
bash scripts/build_macos_app.sh
```

## Architecture & Conventions

- **`bili_downloader/`**: Modular Python core engine (`url_utils`, `api`, `auth`, `danmaku`, `exporter`, `system`, `exceptions`). Keep `requests` and `yt_dlp` lazily imported via `_require_requests()` and `_require_yt_dlp()`.
- **`bili_cli.py`**: Backward-compatible CLI (`info`, `download-video`, `download-audio`, `export`, `auth`, `doctor`) and JSON/JSONL IPC backend (`--progress-json`). Maps `CliError` to exit code `2` and `KeyboardInterrupt` to `130`.
- **`macos/`**: Native SwiftUI macOS 14+ application embedding frozen `bili-engine` inside `BiliDownloader.app/Contents/Resources/engine/`.
- Keep generated artifacts (`downloads/`, `dist/`, `build/`, `macos/.build/`, `.venv/`) untracked.
