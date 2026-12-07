#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Silo Media Player"
EXECUTABLE_NAME="SiloMediaPlayer"
APP_BUNDLE="$ROOT_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

ICON_SRC="$ROOT_DIR/assets/icon.png"
BUILD_TMP="$(mktemp -d /tmp/silo_build.XXXXXX)"
trap 'rm -rf "$BUILD_TMP"' EXIT
export TMPDIR="$BUILD_TMP"
export CLANG_MODULE_CACHE_PATH="$BUILD_TMP/ModuleCache"
mkdir -p "$CLANG_MODULE_CACHE_PATH"

if [[ ! -f "$ICON_SRC" ]]; then
    echo "Error: Missing app icon source at $ICON_SRC" >&2
    exit 1
fi

echo "==> Generating AppIcon.icns from assets/icon.png"
ICONSET_DIR="$BUILD_TMP/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

sips -s format png -z 16 16     "$ICON_SRC" --out "$ICONSET_DIR/icon_16x16.png"      >/dev/null
sips -s format png -z 32 32     "$ICON_SRC" --out "$ICONSET_DIR/icon_16x16@2x.png"   >/dev/null
sips -s format png -z 32 32     "$ICON_SRC" --out "$ICONSET_DIR/icon_32x32.png"      >/dev/null
sips -s format png -z 64 64     "$ICON_SRC" --out "$ICONSET_DIR/icon_32x32@2x.png"   >/dev/null
sips -s format png -z 128 128   "$ICON_SRC" --out "$ICONSET_DIR/icon_128x128.png"    >/dev/null
sips -s format png -z 256 256   "$ICON_SRC" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -s format png -z 256 256   "$ICON_SRC" --out "$ICONSET_DIR/icon_256x256.png"    >/dev/null
sips -s format png -z 512 512   "$ICON_SRC" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -s format png -z 512 512   "$ICON_SRC" --out "$ICONSET_DIR/icon_512x512.png"    >/dev/null
sips -s format png -z 1024 1024 "$ICON_SRC" --out "$ICONSET_DIR/icon_512x512@2x.png" >/dev/null

if ! iconutil -c icns "$ICONSET_DIR" -o "$BUILD_TMP/AppIcon.icns" 2>/dev/null; then
    python3 - "$ICONSET_DIR" "$BUILD_TMP/AppIcon.icns" <<'PY'
import os, struct, sys

iconset_dir, out_path = sys.argv[1], sys.argv[2]
mapping = [
    (b"icp4", "icon_16x16.png"),
    (b"ic11", "icon_16x16@2x.png"),
    (b"icp5", "icon_32x32.png"),
    (b"ic12", "icon_32x32@2x.png"),
    (b"ic07", "icon_128x128.png"),
    (b"ic13", "icon_128x128@2x.png"),
    (b"ic08", "icon_256x256.png"),
    (b"ic14", "icon_256x256@2x.png"),
    (b"ic09", "icon_512x512.png"),
    (b"ic10", "icon_512x512@2x.png"),
]
chunks = bytearray()
for ostype, filename in mapping:
    with open(os.path.join(iconset_dir, filename), "rb") as f:
        data = f.read()
    chunks += ostype + struct.pack(">I", 8 + len(data)) + data

with open(out_path, "wb") as out:
    out.write(b"icns" + struct.pack(">I", 8 + len(chunks)) + chunks)
PY
fi

echo "==> Preparing $APP_NAME.app bundle"
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$BUILD_TMP/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
printf "APPL????" > "$CONTENTS_DIR/PkgInfo"

echo "==> Compiling Swift sources"
SDK_PATH="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"

swiftc \
    -O \
    -swift-version 6 \
    -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
    -sdk "$SDK_PATH" \
    -target "${ARCH}-apple-macos13.0" \
    -framework Cocoa \
    -framework MediaPlayer \
    -framework WebKit \
    -framework Security \
    "$ROOT_DIR/Sources/main.swift" \
    "$ROOT_DIR/Sources/ServerConfig.swift" \
    "$ROOT_DIR/Sources/MediaPlaybackBridge.swift" \
    "$ROOT_DIR/Sources/AppDelegate.swift" \
    "$ROOT_DIR/Sources/KioskWebView.swift" \
    "$ROOT_DIR/Sources/WebHelpers.swift" \
    "$ROOT_DIR/Sources/AuthPopupController.swift" \
    "$ROOT_DIR/Sources/MainWindowController.swift" \
    -o "$MACOS_DIR/$EXECUTABLE_NAME"

echo "==> Code signing bundle (ad-hoc)"
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Built $APP_BUNDLE"
ls -lh "$MACOS_DIR/$EXECUTABLE_NAME" "$RESOURCES_DIR/AppIcon.icns"
