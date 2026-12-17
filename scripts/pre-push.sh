#!/usr/bin/env bash
# pre-push 护栏：模块边界 lint + 行为基线，全绿才放行推送。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "==> 模块边界 lint"
"$ROOT/scripts/lint-boundaries.sh"

echo "==> 行为基线（真实 cao-server + hc）"
"$ROOT/scripts/baseline.sh"

echo "==> 护栏通过，允许推送"
