#!/bin/bash
# 打包并放进「应用程序」，在启动台和聚焦搜索里就能找到。dist/ 里不留副本，否则搜索会出现两个同名应用。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
NAME="AI 额度监测"
TARGET="/Applications/$NAME.app"

"$ROOT/scripts/build-app.sh"
STAGE="$(mktemp -d /Applications/.claude-usage-monitor.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT
mv "$ROOT/dist/$NAME.app" "$STAGE/$NAME.app"
codesign --verify --strict "$STAGE/$NAME.app"
rm -rf "$TARGET"
mv "$STAGE/$NAME.app" "$TARGET"
echo "已安装：$TARGET"
