#!/usr/bin/env bash
# 模块边界 lint：检查 SwiftPM 各模块之间有没有循环依赖或越层依赖。
# 有问题就返回非零。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# lint 跑在独立工具包里：app 包本身编译不过时（循环依赖会编译失败），
# lint 照样能报出循环。
exec swift run \
  --package-path "$ROOT/tools/boundary-lint" \
  --scratch-path "$ROOT/.build-tools" \
  boundary-lint "$ROOT/app" "$ROOT/module-boundaries.json"
