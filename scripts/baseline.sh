#!/usr/bin/env bash
# 行为基线：连真实的 cao-server 与 hc 跑一遍冒烟。
# 有红的就返回非零；真实依赖不在场时按 @requires-live 显式跳过。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

exec swift run \
  --package-path "$ROOT/app" \
  --scratch-path "$ROOT/.build" \
  MuseLoopChecks --baseline
