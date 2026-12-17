#!/bin/zsh
# 机器重启后一键收尾：确认构建恢复 → 重新打包并替换桌面 App → 跑 #53 的验收。
# 用法：cd ~/Desktop/museloop-app && ./scripts/finish-after-reboot.sh
set -e
cd "$(dirname "$0")/.."

echo "== 1) 确认构建恢复 =="
if ! timeout 600 swift build --package-path app --scratch-path .build --product MuseLoop 2>&1 | tail -3; then
  echo "!! 构建仍然卡住（SwiftTermBuildInfoPlugin 死锁），先重启机器再跑本脚本"; exit 1
fi

echo "== 2) 重新打包并替换桌面 App =="
./scripts/package-app.sh | tail -3
find ~/Desktop -maxdepth 1 -name 'MuseLoop.app' -delete 2>/dev/null || true
cp -R .build/package/MuseLoop.app ~/Desktop/MuseLoop.app
echo "已替换 ~/Desktop/MuseLoop.app（$(du -sh ~/Desktop/MuseLoop.app | cut -f1)）"

echo "== 3) 跑 #53 的验收：两条检查连续 3 次全绿 =="
for i in 1 2 3; do
  echo "--- 第 $i 次 ---"
  swift run --package-path app --scratch-path .build MuseLoopChecks --terminal-input 2>&1 | tail -3
  swift run --package-path app --scratch-path .build MuseLoopChecks --terminal-reconnect 2>&1 | tail -3
done

echo "== 4) 全量检查（应仍是 259 通过 / 2 跳过 / 0 失败） =="
swift run --package-path app --scratch-path .build MuseLoopChecks 2>&1 | tail -3

echo "== 收尾说明 =="
echo "- 桌面 App 已换成带标题修复的构建"
echo "- #53 若三次全绿，把 fix/53-flaky-checks 合进 integration/v1 与 dev 再关票"
echo "- 22 条人工真点清单：docs/reference/screenshot-comparison.md"
