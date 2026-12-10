#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MACOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$MACOS_DIR/.." && pwd)"
APP_NAME="Linkage"
APP_VERSION="${VERSION:-1.0.0}"
APP_VERSION="${APP_VERSION#v}"
DIST_DIR="$MACOS_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_BIN_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"
SFX_DST="$RESOURCES_DIR/sfx"

echo "==> Building $APP_NAME (Release, arm64)..."
cd "$MACOS_DIR"
swift build --disable-sandbox -c release

BIN_PATH="$(swift build --disable-sandbox -c release --show-bin-path)/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "ERROR: Compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_BIN_DIR" "$SFX_DST"

cp "$BIN_PATH" "$MACOS_BIN_DIR/$APP_NAME"
cp "$REPO_ROOT/audio/sfx/"*.wav "$SFX_DST/"
ICON_SRC="$MACOS_DIR/Resources/AppIcon.icns"
if [[ ! -f "$ICON_SRC" ]]; then
  echo "ERROR: AppIcon.icns not found at $ICON_SRC" >&2
  exit 1
fi
python3 - "$ICON_SRC" <<'PY'
import struct, sys

path = sys.argv[1]
with open(path, "rb") as f:
    data = f.read()
if len(data) < 8 or data[:4] != b"icns":
    sys.exit(f"ERROR: {path} is not a valid icns file")

chunks = set()
pos = 8
while pos + 8 <= len(data):
    tag, length = struct.unpack(">4sI", data[pos:pos+8])
    if length < 8 or pos + length > len(data):
        sys.exit(f"ERROR: truncated chunk in {path}")
    chunks.add(tag)
    pos += length

required = {b"ic04", b"ic05", b"ic07", b"ic08", b"ic09", b"ic10", b"ic11", b"ic12", b"ic13", b"ic14"}
missing = sorted(t.decode() for t in (required - chunks))
if missing:
    sys.exit(f"ERROR: {path} missing required iconutil chunks: {', '.join(missing)}")
PY
cp "$ICON_SRC" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Linkage</string>
    <key>CFBundleDisplayName</key>
    <string>Linkage</string>
    <key>CFBundleIdentifier</key>
    <string>com.yushen.linkage.timer</string>
    <key>CFBundleVersion</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleExecutable</key>
    <string>Linkage</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> Ad-hoc code signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"
touch "$APP_BUNDLE"

WAV_COUNT="$(ls -1 "$SFX_DST"/*.wav | wc -l | tr -d ' ')"
SHA256="$(shasum -a 256 "$MACOS_BIN_DIR/$APP_NAME" | awk '{print $1}')"
echo "==> Done!"
echo "Bundle:    $APP_BUNDLE"
echo "WAV count: $WAV_COUNT"
echo "Binary SHA-256: $SHA256"
