#!/bin/bash
# 打包成可以直接打开的应用：dist/AI 额度监测.app
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
# shellcheck source=scripts/env.sh
source "$ROOT/scripts/env.sh"

NAME="AI 额度监测"
EXECUTABLE="ClaudeUsageMonitor"
VERSION="2.0.0"
APP="$ROOT/dist/$NAME.app"
ICON="$ROOT/Resources/AppIcon.icns"
FLAGS=(--build-system native --configuration release --package-path "$ROOT" --scratch-path "$ROOT/.build/release-app")

refresh_plan "$ROOT/.build/release-app"
swift build "${FLAGS[@]}" --product "$EXECUTABLE" 2>&1 | grep -vE "build-system native|^\[|^$"
BINARY="$(swift build "${FLAGS[@]}" --show-bin-path 2>/dev/null)/$EXECUTABLE"
[ -f "$ICON" ] || swift "$ROOT/scripts/make-icon.swift" "$ICON"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
CONTENTS="$STAGE/$NAME.app/Contents"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BINARY" "$CONTENTS/MacOS/$EXECUTABLE"
cp "$ICON" "$CONTENTS/Resources/AppIcon.icns"
cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
    <key>CFBundleLocalizations</key><array><string>zh-Hans</string></array>
    <key>CFBundleDisplayName</key><string>$NAME</string>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleIdentifier</key><string>local.claude-usage-monitor</string>
    <key>CFBundleExecutable</key><string>$EXECUTABLE</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
plutil -lint -s "$CONTENTS/Info.plist"
codesign --force --sign - "$STAGE/$NAME.app"
codesign --verify --strict "$STAGE/$NAME.app"

mkdir -p "$ROOT/dist"
rm -rf "$APP"
mv "$STAGE/$NAME.app" "$APP"
echo "已生成：$APP"
