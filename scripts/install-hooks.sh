#!/usr/bin/env bash
# 安装 pre-push 钩子：把 core.hooksPath 指到仓库内的 scripts/git-hooks。
# 钩子跟着仓库走，换机器 clone 完再跑一次本脚本就行。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

git -C "$ROOT" config core.hooksPath scripts/git-hooks

echo "已设置 core.hooksPath = scripts/git-hooks"
echo "钩子位置：$ROOT/scripts/git-hooks/pre-push"
