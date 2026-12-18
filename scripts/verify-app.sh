#!/usr/bin/env bash
# 校验打包产物：plist、图标、签名、自带运行时。都是真实检查，不做桩。
#
# 用法：scripts/verify-app.sh <path/to/MuseLoop.app>
#   MUSELOOP_VERIFY_RUNTIME=1 时额外真跑一次无界面验收（--runtime-selfcheck）。
set -euo pipefail

APP="${1:-}"
if [[ -z "$APP" || ! -d "$APP" ]]; then
  echo "用法：scripts/verify-app.sh <path/to/MuseLoop.app>" >&2
  exit 2
fi
RES="$APP/Contents/Resources"

plutil -lint "$APP/Contents/Info.plist" >/dev/null
test -x "$APP/Contents/MacOS/MuseLoop"
test -f "$RES/AppIcon.icns"

# 自带运行时：C 端产品不能靠用户机器上装过什么。
for f in "$RES/bin/cao-server" "$RES/bin/hc" "$RES/bin/cao-mcp-server" \
         "$RES/runtime/python/bin/python3" \
         "$RES/runtime/herdr/Herdr Core.app/Contents/MacOS/herdr-core"; do
  if [[ ! -e "$f" ]]; then
    echo "缺自带运行时文件：$f" >&2
    exit 1
  fi
done

# 启动器不许写死任何一台机器的路径（换台机器就废）。
if grep -l '/Users/' "$RES"/bin/* >/dev/null 2>&1; then
  echo "启动器里出现了绝对路径（/Users/）：" >&2
  grep -n '/Users/' "$RES"/bin/* >&2
  exit 1
fi

codesign --verify --strict --deep "$APP"

if [[ "${MUSELOOP_VERIFY_RUNTIME:-0}" == "1" ]]; then
  echo "==> 无界面真跑一次自带后端"
  "$APP/Contents/MacOS/MuseLoop" --runtime-selfcheck
fi

echo "校验通过：$APP"
