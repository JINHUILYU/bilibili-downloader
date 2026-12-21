# AGENTS.md

This file provides guidance to coding agents when working with code in this repository.

See [CLAUDE.md](./CLAUDE.md) for build, test, packaging commands, architecture overview, and codebase conventions:

- **Python core & CLI**: `bili_downloader/` + `bili_cli.py` (tested via `python3 -m unittest discover -s tests -p "test_*.py" -v`)
- **Native macOS SwiftUI app**: `macos/` (built via `cd macos && swift build -c release`)
- **Standalone `.app` + `.dmg` bundler**: `bash scripts/build_macos_app.sh`
