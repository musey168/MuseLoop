#!/bin/bash
# 产出「拖到 Applications」的 DMG 安装包。
#
# 布局与背景完全照搬旧版 MuseLoop（musey168/MuseLoop-old 的
# frontend/scripts/build-mac-dmg.mjs，源文件收录在
# brand/assets/dmg/build-mac-dmg.mjs.reference）：
#   窗口 660x400、图标 128px、图标文字 12px
#   MuseLoop.app 在 (170,184)、Applications 在 (490,184)
#   背景图 brand/assets/dmg/background.png（1x）+ background@2x.png（1320x800）
# 做法同样是直接写 .DS_Store，不依赖 Finder / AppleScript / GUI 会话。
#
# 用法：
#   scripts/make-dmg.sh [MuseLoop.app 的路径]
#
# 环境变量：
#   MUSELOOP_APP_PATH      待打包的 .app（默认 .build/package/MuseLoop.app）
#   MUSELOOP_DMG_DIR       DMG 输出目录（默认 .build/package）
#   MUSELOOP_NO_BOOTSTRAP=1 不自动安装 dmgbuild（缺了就退回朴素 DMG）

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS_DIR="$REPO_ROOT/.build-tools"
DMG_TOOLS_DIR="$TOOLS_DIR/dmg"
VENV_DIR="$DMG_TOOLS_DIR/venv"
DMGBUILD_BIN="$VENV_DIR/bin/dmgbuild"

APP_PATH="${1:-${MUSELOOP_APP_PATH:-$REPO_ROOT/.build/package/MuseLoop.app}}"
OUT_DIR="${MUSELOOP_DMG_DIR:-$REPO_ROOT/.build/package}"

# 旧版 DMG_LAYOUT（与 brand/assets/dmg/build-mac-dmg.mjs.reference 一致）
WINDOW_W=660
WINDOW_H=400
ICON_SIZE=128
ICON_TEXT_SIZE=12
APP_X=170
APP_Y=184
APPLICATIONS_X=490
APPLICATIONS_Y=184

BACKGROUND_1X="$REPO_ROOT/brand/assets/dmg/background.png"
BACKGROUND_2X="$REPO_ROOT/brand/assets/dmg/background@2x.png"
ICON_SRC_DIR="$REPO_ROOT/brand/assets/icons"

if [[ ! -d "$APP_PATH" ]]; then
  echo "错误：找不到 App：$APP_PATH" >&2
  echo "先用 scripts/package-app.sh 打包，或用 MUSELOOP_APP_PATH 指定已有 .app" >&2
  exit 1
fi
for f in "$BACKGROUND_1X" "$BACKGROUND_2X"; do
  if [[ ! -f "$f" ]]; then
    echo "错误：缺少背景素材：$f" >&2
    exit 1
  fi
done

# 版本号：优先读 app/packaging/Info.plist，读不到就读 App 自带的 Info.plist
VERSION=""
if [[ -f "$REPO_ROOT/app/packaging/Info.plist" ]]; then
  VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$REPO_ROOT/app/packaging/Info.plist" 2>/dev/null || true)"
fi
if [[ -z "$VERSION" && -f "$APP_PATH/Contents/Info.plist" ]]; then
  VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_PATH/Contents/Info.plist" 2>/dev/null || true)"
fi
VERSION="${VERSION:-0.0.0}"

mkdir -p "$OUT_DIR" "$DMG_TOOLS_DIR"
DMG_PATH="$OUT_DIR/MuseLoop-$VERSION.dmg"
WORK_DIR="$(mktemp -d "$DMG_TOOLS_DIR/work.XXXXXX")"
STAGE_DIR="$WORK_DIR/stage"

echo "==> App：$APP_PATH"
echo "==> 版本：$VERSION"
echo "==> 输出：$DMG_PATH"

# ---------- 0. 工具 ----------
ensure_dmgbuild() {
  [[ -x "$DMGBUILD_BIN" ]] && return 0
  if [[ "${MUSELOOP_NO_BOOTSTRAP:-0}" == "1" ]]; then
    echo "==> 已关闭自动安装（MUSELOOP_NO_BOOTSTRAP=1）" >&2
    return 1
  fi
  if command -v uv >/dev/null 2>&1; then
    echo "==> 安装 dmgbuild 到仓库内的 .build-tools/dmg/venv"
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

# 卷图标 .VolumeIcon.icns：用品牌 App 图标现做一个 icns（旧版用的是同一张应用图标）
make_volume_icon() {
  local iconset="$WORK_DIR/VolumeIcon.iconset"
  local icns="$WORK_DIR/VolumeIcon.icns"
  mkdir -p "$iconset"
  cp "$ICON_SRC_DIR/museloop-app-icon-16.png"   "$iconset/icon_16x16.png"
  cp "$ICON_SRC_DIR/museloop-app-icon-32.png"   "$iconset/icon_16x16@2x.png"
  cp "$ICON_SRC_DIR/museloop-app-icon-32.png"   "$iconset/icon_32x32.png"
  cp "$ICON_SRC_DIR/museloop-app-icon-64.png"   "$iconset/icon_32x32@2x.png"
  cp "$ICON_SRC_DIR/museloop-app-icon-128.png"  "$iconset/icon_128x128.png"
  cp "$ICON_SRC_DIR/museloop-app-icon-256.png"  "$iconset/icon_128x128@2x.png"
  cp "$ICON_SRC_DIR/museloop-app-icon-256.png"  "$iconset/icon_256x256.png"
  cp "$ICON_SRC_DIR/museloop-app-icon-512.png"  "$iconset/icon_256x256@2x.png"
  cp "$ICON_SRC_DIR/museloop-app-icon-512.png"  "$iconset/icon_512x512.png"
  cp "$ICON_SRC_DIR/museloop-app-icon-1024.png" "$iconset/icon_512x512@2x.png"
  iconutil -c icns "$iconset" -o "$icns"
  echo "$icns"
}

# ---------- 1. 打包 ----------
build_with_dmgbuild() {
  local volume_icon="$1"
  local settings="$WORK_DIR/settings.json"
  cat > "$settings" <<JSON
{
  "title": "MuseLoop",
  "format": "UDZO",
  "filesystem": "HFS+",
  "icon": "$volume_icon",
  "icon-size": $ICON_SIZE,
  "text-size": $ICON_TEXT_SIZE,
  "background": "$BACKGROUND_1X",
  "window": {
    "position": { "x": 100, "y": 100 },
    "size": { "width": $WINDOW_W, "height": $WINDOW_H }
  },
  "contents": [
    { "path": "$APP_PATH", "x": $APP_X, "y": $APP_Y, "type": "file" },
    { "path": "/Applications", "x": $APPLICATIONS_X, "y": $APPLICATIONS_Y, "type": "link", "name": "Applications" }
  ]
}
JSON
  # dmgbuild 会把同目录的 background@2x.png 合并成一张 HiDPI TIFF（与旧版 electron-builder 同一机制）
  "$DMGBUILD_BIN" -s "$settings" "MuseLoop" "$DMG_PATH"
}

build_plain() {
  echo "==> 退回朴素 DMG（无 dmgbuild，无窗口布局与背景）"
  mkdir -p "$STAGE_DIR"
  cp -R "$APP_PATH" "$STAGE_DIR/MuseLoop.app"
  ln -s /Applications "$STAGE_DIR/Applications"
  hdiutil create -volname "MuseLoop" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
}

if ensure_dmgbuild; then
  VOLUME_ICON="$(make_volume_icon)"
  build_with_dmgbuild "$VOLUME_ICON"
  LAYOUT_MODE="dmgbuild"
else
  echo "警告：未找到 ${DMGBUILD_BIN}，走朴素 DMG" >&2
  echo "提示：朴素 DMG 没有安装窗口布局与背景。要完整布局，先让网络可用并重跑一次" >&2
  echo "      （脚本会自动把 dmgbuild 装进仓库内的 .build-tools/dmg/venv），" >&2
  echo "      或手动执行：uv venv --python 3.13 .build-tools/dmg/venv &&" >&2
  echo "      uv pip install --python .build-tools/dmg/venv/bin/python dmgbuild" >&2
  build_plain
  LAYOUT_MODE="plain"
fi

echo "==> 布局模式：$LAYOUT_MODE"
ls -lh "$DMG_PATH"

# ---------- 2. 校验 ----------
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
  echo "==> 卷内背景图"
  ls -la "$VERIFY_MOUNT"
  test -e "$VERIFY_MOUNT/.DS_Store" && echo ".DS_Store 存在"
fi
hdiutil detach "$VERIFY_MOUNT" -quiet

if [[ "$LAYOUT_MODE" == "dmgbuild" ]]; then
  echo "==> 布局校验（旧版 checkMacDmgLayout 移植版）"
  node "$REPO_ROOT/scripts/check-dmg-layout.mjs" "$DMG_PATH"
else
  echo "==> 朴素 DMG：未做布局校验"
fi
if [[ "$LAYOUT_MODE" == "dmgbuild" ]]; then
  echo "==> 全部校验通过"
else
  echo "==> 基础校验通过（朴素 DMG，无窗口布局与背景）"
fi
