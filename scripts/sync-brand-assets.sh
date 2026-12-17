#!/usr/bin/env bash
# 把品牌素材包里的运行时素材同步到 App 的资源目录。
# 品牌素材包是唯一事实来源，App 里只放同步过去的副本。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESOURCES="$ROOT/app/Sources/MuseLoopKit/Resources"

mkdir -p "$RESOURCES/Mascot"
cp "$ROOT/brand/assets/mascot-tokens.json" "$RESOURCES/mascot-tokens.json"
cp "$ROOT/brand/mascot-cutout.png" "$RESOURCES/Mascot/mascot-cutout.png"

echo "已同步品牌素材到 app/Sources/MuseLoopKit/Resources"
