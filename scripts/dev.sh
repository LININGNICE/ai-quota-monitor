#!/bin/bash
# 开发用快速构建（增量编译约 1 到 5 秒）。
# 用法：
#   scripts/dev.sh build <包名|app>
#   scripts/dev.sh test  <包名|app> [swift test 的其他参数]
#   scripts/dev.sh run   <包名|app> <可执行目标> [参数]
#   scripts/dev.sh lint  <包名|app>
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
# shellcheck source=scripts/env.sh
source "$ROOT/scripts/env.sh"
ACTION="${1:?缺少动作}"
NAME="${2:?缺少包名}"
shift 2
if [ "$NAME" = "app" ]; then DIR="$ROOT"; else DIR="$ROOT/Packages/$NAME"; fi

FLAGS=(--build-system native --package-path "$DIR" --scratch-path "$DIR/.build/dev")
DEV="/Library/Developer/CommandLineTools/Library/Developer"
if [ -d "$DEV/Frameworks/Testing.framework" ]; then
    # 命令行工具自带的测试框架不在默认搜索路径里。
    FLAGS+=(-Xswiftc -F -Xswiftc "$DEV/Frameworks" -Xlinker -F -Xlinker "$DEV/Frameworks")
    FLAGS+=(-Xlinker -rpath -Xlinker "$DEV/Frameworks" -Xlinker -rpath -Xlinker "$DEV/usr/lib")
    FLAGS+=(-Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing)
fi

refresh_plan "$DIR/.build/dev"

case "$ACTION" in
    build) swift build "${FLAGS[@]}" "$@" 2>&1 | grep -vE "build-system native|^\[|^$" ;;
    test) swift test "${FLAGS[@]}" "$@" 2>&1 | grep -vE "build-system native|^\[|^$" ;;
    run) swift run "${FLAGS[@]}" "$@" 2>&1 | grep -vE "build-system native|^\[|^$" ;;
    lint) swift format lint --strict --recursive --configuration "$ROOT/.swift-format" "$DIR/Sources" "$DIR/Tests" ;;
    *) echo "未知动作：$ACTION" >&2; exit 2 ;;
esac
