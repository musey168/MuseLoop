#!/usr/bin/env bash
# 打包 MuseLoop.app：SwiftPM 构建 + 组装 .app + 生成品牌图标 + ad-hoc 签名。
# 用法：
#   scripts/package-app.sh [--output-dir DIR] [--configuration debug|release] [--skip-build]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGE_DIR="${ROOT}/app"
OUTPUT_DIR="$ROOT/.build/package"
CONFIGURATION="release"
SKIP_BUILD=0
SCRATCH_PATH="$ROOT/.build"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output-dir) OUTPUT_DIR="$2"; shift 2 ;;
    --configuration) CONFIGURATION="$2"; shift 2 ;;
    --skip-build) SKIP_BUILD=1; shift ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

APP="$OUTPUT_DIR/MuseLoop.app"
ICON_SOURCE="$ROOT/brand/assets/icons/museloop-app-icon-1024.png"

echo "==> 打包 MuseLoop.app（${CONFIGURATION}）"

if [[ "$SKIP_BUILD" != "1" ]]; then
  echo "==> swift build"
  swift build --package-path "$PACKAGE_DIR" --configuration "$CONFIGURATION" --scratch-path "$SCRATCH_PATH" --product MuseLoop
fi

# 用 SwiftPM 自己报产物目录，不写死架构名（Intel / Apple Silicon 都对）
BIN_DIR="$(swift build --package-path "$PACKAGE_DIR" --configuration "$CONFIGURATION" --scratch-path "$SCRATCH_PATH" --show-bin-path)"
BINARY="$BIN_DIR/MuseLoop"
if [[ ! -x "$BINARY" ]]; then
  echo "找不到可执行文件：$BINARY" >&2
  exit 1
fi

echo "==> 组装 $APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/MuseLoop"
cp "$PACKAGE_DIR/packaging/Info.plist" "$APP/Contents/Info.plist"

# ---------------------------------------------------------------- 溯源（票 #82）
# 把这个包来自哪个 commit、是不是脏工作区、什么时候打的，写进 Info.plist。
# 这样任何一个发出去的包都能回答「你是从哪段代码来的」，不用靠人记。
GIT_COMMIT="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || true)"
GIT_DIRTY="false"
if [[ -n "$GIT_COMMIT" ]] && ! git -C "$ROOT" diff --quiet HEAD -- 2>/dev/null; then
  GIT_DIRTY="true"
fi
if [[ -z "$GIT_COMMIT" ]]; then
  GIT_COMMIT="unknown"
fi
BUILD_TIME="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
set_plist_value() {
  /usr/libexec/PlistBuddy -c "Set :$1 $2" "$APP/Contents/Info.plist" >/dev/null 2>&1     || /usr/libexec/PlistBuddy -c "Add :$1 string $2" "$APP/Contents/Info.plist" >/dev/null
}
set_plist_value MUSELOOPGitCommit "$GIT_COMMIT"
set_plist_value MUSELOOPGitDirty "$GIT_DIRTY"
set_plist_value MUSELOOPBuildTime "$BUILD_TIME"
echo "    commit=$GIT_COMMIT dirty=$GIT_DIRTY built=$BUILD_TIME"

# 更新源地址（票 #82）：appcast 放在哪儿由发布时决定，
# 打包时用 MUSELOOP_APPCAST_URL 指定；没给就不写这个键（App 不做自动检查）。
if [[ -n "${MUSELOOP_APPCAST_URL:-}" ]]; then
  set_plist_value SUFeedURL "$MUSELOOP_APPCAST_URL"
  echo "    SUFeedURL=$MUSELOOP_APPCAST_URL"
fi

# SwiftPM 生成的资源 bundle（品牌素材副本）随 App 一起带走
RESOURCE_BUNDLE="$BIN_DIR/MuseLoop_MuseLoopKit.bundle"
if [[ -d "$RESOURCE_BUNDLE" ]]; then
  cp -R "$RESOURCE_BUNDLE" "$APP/Contents/Resources/"
else
  echo "找不到资源 bundle：$RESOURCE_BUNDLE" >&2
  exit 1
fi

# App 自带两个 daemon 的可执行文件：App 拉起 daemon 时优先用自带这一份，
# 找不到才回落到 PATH 上的安装位置。
echo "==> 带上 daemon 可执行文件"
DAEMON_BIN="$APP/Contents/Resources/bin"
mkdir -p "$DAEMON_BIN"
copy_daemon() {
  local name="$1"
  local src
  src="$(command -v "$name" 2>/dev/null || true)"
  if [ -n "$src" ] && [ -x "$src" ]; then
    cp -L "$src" "$DAEMON_BIN/$name"
    chmod +x "$DAEMON_BIN/$name"
    echo "    $name <- $src"
  else
    echo "    警告：本机找不到 $name，App 会回落到 PATH 上的安装位置"
  fi
}
copy_daemon cao-server
copy_daemon hc

# ------------------------------------------------- 自动更新框架（票 #82）
# Sparkle 2 是二进制 framework（SwiftPM binary target）。可执行文件在链接期就记了
# @rpath/Sparkle.framework/Versions/B/Sparkle，所以必须把 framework 塞进 App 的
# Contents/Frameworks，并给可执行文件补上 @executable_path/../Frameworks 这条 rpath，
# 否则打包出来的 App 起不来（dyld 找不到 framework）。
# 解析真实路径：SwiftPM 放在 bin 目录里的 Sparkle.framework 可能只是指向
# artifacts 的符号链接，拷贝时要的是它指向的那个真目录。
resolve_path() {
  python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1" 2>/dev/null || echo "$1"
}

find_sparkle_framework() {
  local candidate resolved
  for candidate in "$BIN_DIR/Sparkle.framework"; do
    if [[ -d "$candidate" ]]; then
      resolved="$(resolve_path "$candidate")"
      echo "$resolved"
      return 0
    fi
  done
  # SwiftPM 把二进制 target 的产物放在 artifacts 下，按 slice 目录找。
  candidate="$(find "$SCRATCH_PATH/artifacts" -maxdepth 6 -type d -name 'Sparkle.framework' -path '*Sparkle.xcframework*' 2>/dev/null | head -1)"
  if [[ -n "$candidate" ]]; then
    resolve_path "$candidate"
    return 0
  fi
  return 1
}

if SPARKLE_FRAMEWORK="$(find_sparkle_framework)"; then
  echo "==> 嵌入 Sparkle.framework"
  mkdir -p "$APP/Contents/Frameworks"
  # 旧目录先清掉（用 find -delete，不用 rm -rf）。
  if [[ -d "$APP/Contents/Frameworks/Sparkle.framework" ]]; then
    find "$APP/Contents/Frameworks/Sparkle.framework" -depth -delete
  fi
  # 不能带 -L：macOS 的 versioned framework 内部靠符号链接串起来
  #（Sparkle -> Versions/Current/Sparkle、Resources -> Versions/Current/Resources），
  # 解开符号链接会把 framework 结构搞坏，codesign 会报「bundle format is ambiguous」。
  cp -R "$SPARKLE_FRAMEWORK" "$APP/Contents/Frameworks/Sparkle.framework"
  chmod -R u+w "$APP/Contents/Frameworks/Sparkle.framework"
  # 二进制里的 rpath 要指向 App 内部，不能指向构建目录。
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/MuseLoop"
  codesign --force --sign - --timestamp=none "$APP/Contents/Frameworks/Sparkle.framework"
  echo "    $SPARKLE_FRAMEWORK"
else
  echo "错误：找不到 Sparkle.framework（Sparkle 依赖没解出来？）" >&2
  exit 1
fi

echo "==> 用品牌素材生成应用图标"
ICONSET="$OUTPUT_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"
make_icon() {
  sips -s format png -z "$1" "$1" "$ICON_SOURCE" --out "$ICONSET/icon_$2.png" >/dev/null
}
make_icon 16 16x16
make_icon 32 16x16@2x
make_icon 32 32x32
make_icon 64 32x32@2x
make_icon 128 128x128
make_icon 256 128x128@2x
make_icon 256 256x256
make_icon 512 256x256@2x
make_icon 512 512x512
make_icon 1024 512x512@2x
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> ad-hoc 签名"
codesign --force --sign - --timestamp=none "$APP/Contents/MacOS/MuseLoop"
codesign --force --sign - --timestamp=none --deep "$APP"

echo "==> 校验"
"$ROOT/scripts/verify-app.sh" "$APP"

echo "$APP"
