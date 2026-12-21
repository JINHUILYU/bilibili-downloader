#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/homebrew/bin:$HOME/.local/bin:$HOME/.cargo/bin:$PATH"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="BiliDownloader"
ARCH="$(uname -m)"
DIST_DIR="$ROOT_DIR/dist"
BUILD_WORK_DIR="$ROOT_DIR/build"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
DMG_STAGING="$BUILD_WORK_DIR/dmg-staging"

echo "==> [1/6] Ensuring Python build virtual environment..."
if [[ ! -x "$ROOT_DIR/.venv/bin/python3" ]]; then
    if command -v uv >/dev/null 2>&1; then
        uv venv "$ROOT_DIR/.venv"
    else
        python3 -m venv "$ROOT_DIR/.venv"
    fi
fi

if command -v uv >/dev/null 2>&1; then
    uv pip install --python "$ROOT_DIR/.venv/bin/python3" -r "$ROOT_DIR/requirements.txt" pyinstaller
else
    "$ROOT_DIR/.venv/bin/pip" install -r "$ROOT_DIR/requirements.txt" pyinstaller
fi

VERSION="$("$ROOT_DIR/.venv/bin/python3" -c 'import bili_downloader; print(bili_downloader.__version__)')"
DMG_NAME="${APP_NAME}-v${VERSION}-macOS-${ARCH}.dmg"
ZIP_NAME="${APP_NAME}-v${VERSION}-macOS-${ARCH}.zip"

echo "==> [2/6] Freezing standalone bili-engine via PyInstaller..."
rm -rf "$BUILD_WORK_DIR/pyinstaller" "$BUILD_WORK_DIR/engine-dist"
"$ROOT_DIR/.venv/bin/pyinstaller" \
    --noconfirm \
    --clean \
    --onedir \
    --name bili-engine \
    --workpath "$BUILD_WORK_DIR/pyinstaller" \
    --specpath "$BUILD_WORK_DIR/pyinstaller" \
    --distpath "$BUILD_WORK_DIR/engine-dist" \
    --collect-all yt_dlp \
    --collect-all certifi \
    "$ROOT_DIR/bili_cli.py"

echo "==> [3/6] Building native SwiftUI macOS binary..."
(
    cd "$ROOT_DIR/macos"
    swift build -c release
)
SWIFT_BIN="$(cd "$ROOT_DIR/macos" && swift build -c release --show-bin-path)/${APP_NAME}"

echo "==> [4/6] Generating Retina AppIcon.icns & assembling ${APP_NAME}.app..."
rm -rf "$APP_BUNDLE"
mkdir -p \
    "$APP_BUNDLE/Contents/MacOS" \
    "$APP_BUNDLE/Contents/Resources/engine"

cp "$ROOT_DIR/macos/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
printf "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"
cp "$SWIFT_BIN" "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
chmod +x "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"

swift "$ROOT_DIR/scripts/generate_app_icon.swift" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp -R "$BUILD_WORK_DIR/engine-dist/bili-engine" "$APP_BUNDLE/Contents/Resources/engine/bili-engine"

echo "==> [5/6] Signing & verifying ${APP_NAME}.app bundle..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> [6/6] Packaging distributable DMG & ZIP archives..."
rm -rf "$DMG_STAGING" "$DIST_DIR/$DMG_NAME" "$DIST_DIR/$ZIP_NAME"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/${APP_NAME}.app"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDZO \
    "$DIST_DIR/$DMG_NAME"

ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$DIST_DIR/$ZIP_NAME"

(
    cd "$DIST_DIR"
    shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > SHA256SUMS.txt
    cat SHA256SUMS.txt
)

echo ""
echo "Build complete!"
echo "  App Bundle : $APP_BUNDLE"
echo "  DMG Image  : $DIST_DIR/$DMG_NAME"
echo "  ZIP Archive: $DIST_DIR/$ZIP_NAME"
