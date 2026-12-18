#!/usr/bin/env bash
# 在一个干净的 scratch 目录里构建，构建成功后把它换回 .build。
#
# 为什么需要这一步：SwiftPM 的插件阶段（SwiftTermBuildInfoPlugin）在多个工作树
# 同时构建时会死锁；换一个新的 scratch 目录能绕开。更关键的是换完之后必须清掉
# ModuleCache —— pcm 里写死了构建时的绝对路径，不清就会编译失败
# （scripts/swap-build-dir.sh 负责这一步）。
#
# 用法：scripts/build-in-clean-scratch.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PACKAGE_DIR="$ROOT/app"
TARGET="$ROOT/.build"

FRESH="$(mktemp -d /tmp/museloop-build-XXXXXX)"
echo "==> 干净的 scratch 目录：$FRESH"

# 依赖状态（checkouts / repositories / workspace-state.json）拷过去，省得重新拉依赖。
if [[ -d "$TARGET/checkouts" ]]; then
  cp -R "$TARGET/checkouts" "$FRESH/checkouts"
fi
if [[ -d "$TARGET/repositories" ]]; then
  cp -R "$TARGET/repositories" "$FRESH/repositories"
fi
if [[ -f "$TARGET/workspace-state.json" ]]; then
  cp "$TARGET/workspace-state.json" "$FRESH/workspace-state.json"
fi

# product 用 --product，target（MuseLoopChecks 是 executableTarget）用 --target。
swift build --package-path "$PACKAGE_DIR" --scratch-path "$FRESH" --product MuseLoop
swift build --package-path "$PACKAGE_DIR" --scratch-path "$FRESH" --target MuseLoopChecks

# 换回 .build，并清掉 ModuleCache（pcm 里写死了旧路径）。
"$ROOT/scripts/swap-build-dir.sh" "$FRESH" "$TARGET"
