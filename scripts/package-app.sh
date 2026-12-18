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

# SwiftPM 生成的资源 bundle（品牌素材副本）随 App 一起带走
RESOURCE_BUNDLE="$BIN_DIR/MuseLoop_MuseLoopKit.bundle"
if [[ -d "$RESOURCE_BUNDLE" ]]; then
  cp -R "$RESOURCE_BUNDLE" "$APP/Contents/Resources/"
else
  echo "找不到资源 bundle：$RESOURCE_BUNDLE" >&2
  exit 1
fi

# 自带后端运行时：C 端产品不能假设用户机器上装过 CAO / herdr-core
# （用户 2026-12-18：别人下载这个 App 也要能直接用，删掉本机的 herdr 与 CAO 也能跑起来）。
# 具体怎么带（cao-server 是 uv 工具环境 156MB，herdr-core 13MB）见任务说明：
#   /Users/csb/Desktop/museloop-tasks/race2/TASK-BUNDLE-RUNTIME.md
echo "==> 自带后端运行时"
"$ROOT/scripts/bundle-runtime.sh" --app "$APP"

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
