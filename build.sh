#!/usr/bin/env bash
# 构建 Blood UI Web Wasm 产物，并复制浏览器宿主机 JS 与 WGSL 着色器到 dist/
set -euo pipefail

# 定位项目根目录与输出目录
ROOT="$(cd "$(dirname "$0")" && pwd)"
DIST="$ROOT/dist"

# 优先纳入 Homebrew LLVM Clang 23 与 lld (wasm-ld)
export PATH="/usr/local/opt/llvm/bin:/usr/local/opt/lld/bin:/opt/homebrew/opt/llvm/bin:/opt/homebrew/opt/lld/bin:$HOME/.blood/bin:$PATH"

# 若系统未装独立 lld，尝试复用本机 rustup 自带的 wasm-ld
if ! command -v wasm-ld >/dev/null 2>&1 && command -v rustc >/dev/null 2>&1; then
    SYSROOT="$(rustc --print sysroot 2>/dev/null || true)"
    HOST_TRIPLE="$(rustc -vV 2>/dev/null | awk '/^host:/{print $2}' || true)"
    if [[ -n "$SYSROOT" && -n "$HOST_TRIPLE" && -x "$SYSROOT/lib/rustlib/$HOST_TRIPLE/bin/gcc-ld/wasm-ld" ]]; then
        export BLOOD_WASM_LD="$SYSROOT/lib/rustlib/$HOST_TRIPLE/bin/gcc-ld/wasm-ld"
        export PATH="$SYSROOT/lib/rustlib/$HOST_TRIPLE/bin/gcc-ld:$PATH"
    fi
fi

# 检查必要工具是否就绪
command -v blood >/dev/null 2>&1 || { echo "缺少 blood 编译器" >&2; exit 1; }
command -v wasm-ld >/dev/null 2>&1 || { echo "缺少 wasm-ld（macOS 可执行: brew install lld 或安装 rustup）" >&2; exit 1; }

# 切回项目目录锁定并编译 Wasm 模块（使用 --dev 产出非 LTO 对象文件，兼容 rustup 自带的 LLD 22）
cd "$ROOT"
blood pkg lock
mkdir -p "$DIST"
blood build blood_ui_web_wasm_components_demo --dev --cdylib --target wasm32-unknown-unknown -o "$DIST/surface.wasm"

# 从 package.lock 读取已锁定的 ui 与 ui.web 包哈希，精确定位缓存目录
CACHE_ROOT="${XDG_CACHE_HOME:-$HOME/.cache}/blood/v1/pkgs"
find_locked_dir() {
    local target="$1"
    awk -v tgt="$target" '
        /name: "/ { cur = $0; sub(/.*name: "/, "", cur); sub(/".*/, "", cur) }
        /hash: "blake3:/ && cur == tgt { h = $0; sub(/.*blake3:/, "", h); sub(/".*/, "", h); print h; exit }
    ' "$ROOT/package.lock"
}
UI_HASH="$(find_locked_dir "ui")"
WEB_HASH="$(find_locked_dir "ui.web")"
UI_DIR="$CACHE_ROOT/$UI_HASH"
WEB_DIR="$CACHE_ROOT/$WEB_HASH"
if [[ -z "$UI_HASH" || ! -f "$UI_DIR/linux/shaders.wgsl.inc" ]]; then
    echo "未在 $CACHE_ROOT 找到锁定的 ui 包（$UI_HASH）" >&2
    exit 1
fi
if [[ -z "$WEB_HASH" || ! -d "$WEB_DIR/js" ]]; then
    echo "未在 $CACHE_ROOT 找到锁定的 ui.web 包（$WEB_HASH）" >&2
    exit 1
fi

# 复制零打包浏览器宿主模块、WebGPU 着色器与入口页面（显式设为可写以支持重复构建）
for f in abi.js trap.js host.js window.js render.js editor.js; do
    install -m 644 "$WEB_DIR/js/$f" "$DIST/$f"
done
# 放宽 render.js 中 paintRun 对单个 TextRun 的硬 rect 裁剪，避免 OutlineText 估算偏窄导致切字
if command -v node >/dev/null 2>&1; then
    node -e '
        const fs = require("fs");
        const p = process.argv[1];
        const src = fs.readFileSync(p, "utf8");
        const next = src.replace(
            "      ink.beginPath()\n      ink.rect(x, y, w, h)\n      ink.clip()",
            "      // Allow slight browser font-metric overrun over OutlineText estimate."
        );
        if (next === src) {
            console.error("warn: paintRun clip pattern not found in render.js");
        } else {
            fs.writeFileSync(p, next);
        }
    ' "$DIST/render.js"
fi
install -m 644 "$UI_DIR/linux/shaders.wgsl.inc" "$DIST/ui.wgsl"
install -m 644 "$ROOT/index.html" "$DIST/index.html"

# 输出启动提示
echo "已生成: $DIST"
echo "本地启动: python3 -m http.server -d dist"
