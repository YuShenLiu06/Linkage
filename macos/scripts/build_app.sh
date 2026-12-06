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
if [[ -f "$MACOS_DIR/Resources/AppIcon.icns" ]]; then
  cp "$MACOS_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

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

WAV_COUNT="$(ls -1 "$SFX_DST"/*.wav | wc -l | tr -d ' ')"
SHA256="$(shasum -a 256 "$MACOS_BIN_DIR/$APP_NAME" | awk '{print $1}')"
echo "==> Done!"
echo "Bundle:    $APP_BUNDLE"
echo "WAV count: $WAV_COUNT"
echo "Binary SHA-256: $SHA256"
