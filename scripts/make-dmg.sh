#!/bin/bash
# 产出「拖到 Applications」的 DMG 安装包。
#
# 用法：
#   scripts/make-dmg.sh [MuseLoop.app 的路径]
#
# 环境变量：
#   MUSELOOP_APP_PATH   待打包的 .app（默认 .build/package/MuseLoop.app）
#   MUSELOOP_DMG_DIR    DMG 输出目录（默认 .build/package）
#   MUSELOOP_NO_BOOTSTRAP=1  不自动安装 dmgbuild（缺了就退回朴素 DMG）
#
# 不修改 scripts/package-app.sh 的既有行为；本脚本只是额外产物。

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS_DIR="$REPO_ROOT/.build-tools"
VENV_DIR="$TOOLS_DIR/venv"
DMGBUILD_BIN="$VENV_DIR/bin/dmgbuild"

APP_PATH="${1:-${MUSELOOP_APP_PATH:-$REPO_ROOT/.build/package/MuseLoop.app}}"
OUT_DIR="${MUSELOOP_DMG_DIR:-$REPO_ROOT/.build/package}"

if [[ ! -d "$APP_PATH" ]]; then
  echo "错误：找不到 App：$APP_PATH" >&2
  echo "先用 scripts/package-app.sh 打包，或用 MUSELOOP_APP_PATH 指定已有 .app" >&2
  exit 1
fi

# 版本号：优先读 app/packaging/Info.plist，读不到就读 App 自带的 Info.plist
VERSION=""
if [[ -f "$REPO_ROOT/app/packaging/Info.plist" ]]; then
  VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$REPO_ROOT/app/packaging/Info.plist" 2>/dev/null || true)"
fi
if [[ -z "$VERSION" && -f "$APP_PATH/Contents/Info.plist" ]]; then
  VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_PATH/Contents/Info.plist" 2>/dev/null || true)"
fi
VERSION="${VERSION:-0.0.0}"

mkdir -p "$OUT_DIR" "$TOOLS_DIR/bin"
DMG_PATH="$OUT_DIR/MuseLoop-$VERSION.dmg"
WORK_DIR="$(mktemp -d "$TOOLS_DIR/dmg-work.XXXXXX")"
STAGE_DIR="$WORK_DIR/stage"
BACKGROUND="$WORK_DIR/background.png"
WINDOW_W=660
WINDOW_H=400

echo "==> App：$APP_PATH"
echo "==> 版本：$VERSION"
echo "==> 输出：$DMG_PATH"

# ---------- 1. 生成窗口背景图 ----------
ensure_dmgbuild() {
  [[ -x "$DMGBUILD_BIN" ]] && return 0
  [[ "${MUSELOOP_NO_BOOTSTRAP:-0}" == "1" ]] && return 1
  if command -v uv >/dev/null 2>&1; then
    echo "==> 安装 dmgbuild 到仓库内的 .build-tools/venv"
    uv venv --python 3.13 "$VENV_DIR" >/dev/null 2>&1 || return 1
    uv pip install --python "$VENV_DIR/bin/python" dmgbuild >/dev/null 2>&1 || return 1
  elif command -v python3 >/dev/null 2>&1; then
    python3 -m venv "$VENV_DIR" >/dev/null 2>&1 || return 1
    "$VENV_DIR/bin/pip" install dmgbuild >/dev/null 2>&1 || return 1
  else
    return 1
  fi
  [[ -x "$DMGBUILD_BIN" ]]
}

make_background() {
  if [[ ! -x "$TOOLS_DIR/bin/make-dmg-background" ]]; then
    echo "==> 编译背景图生成器（swiftc，不走 SwiftPM）"
    swiftc "$REPO_ROOT/scripts/make-dmg-background.swift" -o "$TOOLS_DIR/bin/make-dmg-background"
  fi
  "$TOOLS_DIR/bin/make-dmg-background" "$BACKGROUND" "$WINDOW_W" "$WINDOW_H" 2
}

# ---------- 2. 打包 ----------
build_with_dmgbuild() {
  local settings="$WORK_DIR/settings.json"
  cat > "$settings" <<JSON
{
  "title": "MuseLoop",
  "format": "UDZO",
  "filesystem": "HFS+",
  "icon-size": 96,
  "background": "$BACKGROUND",
  "window": {
    "position": { "x": 100, "y": 100 },
    "size": { "width": $WINDOW_W, "height": $WINDOW_H }
  },
  "contents": [
    { "path": "$APP_PATH", "x": 170, "y": 210, "type": "file" },
    { "path": "/Applications", "x": 490, "y": 210, "type": "link", "name": "Applications" }
  ]
}
JSON
  "$DMGBUILD_BIN" -s "$settings" "MuseLoop" "$DMG_PATH"
}

build_plain() {
  echo "==> 退回朴素 DMG（无 dmgbuild，无窗口布局与背景）"
  mkdir -p "$STAGE_DIR"
  cp -R "$APP_PATH" "$STAGE_DIR/MuseLoop.app"
  ln -s /Applications "$STAGE_DIR/Applications"
  hdiutil create -volname "MuseLoop" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
}

if ensure_dmgbuild && command -v swiftc >/dev/null 2>&1; then
  make_background
  build_with_dmgbuild
  LAYOUT_MODE="dmgbuild"
else
  echo "警告：未找到 $DMGBUILD_BIN 或 swiftc，走朴素 DMG" >&2
  build_plain
  LAYOUT_MODE="plain"
fi

echo "==> 布局模式：$LAYOUT_MODE"
ls -lh "$DMG_PATH"

# ---------- 3. 校验 ----------
VERIFY_MOUNT="$(mktemp -d /tmp/museloop-dmg-verify.XXXXXX)"
cleanup() {
  hdiutil detach "$VERIFY_MOUNT" -quiet >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "==> hdiutil verify"
hdiutil verify "$DMG_PATH"

echo "==> 挂载校验"
hdiutil attach "$DMG_PATH" -nobrowse -readonly -mountpoint "$VERIFY_MOUNT" >/dev/null
ls -la "$VERIFY_MOUNT"
echo "==> Applications 是否为符号链接"
test -L "$VERIFY_MOUNT/Applications" && readlink "$VERIFY_MOUNT/Applications"
echo "==> codesign 校验"
codesign --verify --strict --deep "$VERIFY_MOUNT/MuseLoop.app" && echo "codesign OK"
if [[ "$LAYOUT_MODE" == "dmgbuild" ]]; then
  echo "==> 背景图与 .DS_Store"
  ls -la "$VERIFY_MOUNT"
  test -e "$VERIFY_MOUNT/.DS_Store" && echo ".DS_Store 存在"
fi
hdiutil detach "$VERIFY_MOUNT" -quiet
echo "==> 全部校验通过"
