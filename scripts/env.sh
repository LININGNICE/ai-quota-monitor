# 选择可用的 macOS SDK。
# 只装了命令行工具时，27.x SDK 的 SwiftUI 宏需要完整 Xcode，所以改用 26.x SDK。
CLT_ROOT="/Library/Developer/CommandLineTools"
if [ -z "${SDKROOT:-}" ] && [ "$(xcode-select -p 2>/dev/null)" = "$CLT_ROOT" ]; then
    for sdk in "$CLT_ROOT/SDKs/MacOSX26.5.sdk" "$CLT_ROOT/SDKs/MacOSX26.sdk"; do
        if [ -d "$sdk" ]; then
            export SDKROOT="$sdk"
            break
        fi
    done
fi

# 新增或删除源文件后，SwiftPM 可能仍用旧的文件清单，报「cannot find … in scope」。
# 源码目录比清单新时删掉清单，让它重新生成；编译结果保留，不影响速度。
refresh_plan() {
    local scratch="$1" plan
    for plan in "$scratch"/*.yaml; do
        [ -f "$plan" ] || continue
        if [ -n "$(find "$ROOT/Sources" "$ROOT/Tests" "$ROOT/Packages" -name .build -prune -o -type d -newer "$plan" -print | head -1)" ]; then
            rm -f "$plan"
        fi
    done
}
