#!/usr/bin/env bash
# 校验打包产物：plist、图标、签名、自检输出。都是真实检查，不做桩。
set -euo pipefail

APP="${1:-}"
if [[ -z "$APP" || ! -d "$APP" ]]; then
  echo "用法：scripts/verify-app.sh <path/to/MuseLoop.app>" >&2
  exit 2
fi

plutil -lint "$APP/Contents/Info.plist" >/dev/null
test -x "$APP/Contents/MacOS/MuseLoop"
test -f "$APP/Contents/Resources/AppIcon.icns"
codesign --verify --strict --deep "$APP"
SELF_CHECK="$("$APP/Contents/MacOS/MuseLoop" --self-check)"
echo "自检输出：$SELF_CHECK"

echo "校验通过：$APP"
