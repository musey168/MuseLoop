#!/usr/bin/env bash
# 启动耗时与常驻内存基线（票 #8）。
#
# 测的是真实产物：打包好的 MuseLoop.app。每一轮都真把 App 拉起来，
# 量两件事：
#   - 启动耗时：进程拉起到主窗口出现在屏幕上；
#   - 常驻内存：窗口出现后静置采样期间的常驻集大小（RSS）。
#
# 用法：scripts/startup-perf.sh [轮数]   默认 3 轮，同一组输入重复跑，看波动。
# 每轮的原始数字写到 .build/perf-startup/run-N.json，轮次摘要打在最后。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROUNDS="${1:-3}"
OUT_DIR="${MUSELOOP_STARTUP_OUT_DIR:-$ROOT/.build/perf-startup}"
APP_BUNDLE="${MUSELOOP_STARTUP_APP:-$ROOT/.build/package/MuseLoop.app}"
IDLE_SECONDS="${MUSELOOP_STARTUP_IDLE_SECONDS:-10}"

mkdir -p "$OUT_DIR"

# 没有打包产物就先用票 #2 的打包脚本打一个（复用它的产物，不另起炉灶）。
if [[ ! -x "$APP_BUNDLE/Contents/MacOS/MuseLoop" ]]; then
  echo "==> 没找到 $APP_BUNDLE，先打包"
  "$ROOT/scripts/package-app.sh"
fi

for round in $(seq 1 "$ROUNDS"); do
  echo "==> 第 $round 轮 / 共 $ROUNDS 轮"
  MUSELOOP_STARTUP_APP="$APP_BUNDLE" \
  MUSELOOP_STARTUP_IDLE_SECONDS="$IDLE_SECONDS" \
  MUSELOOP_STARTUP_JSON="$OUT_DIR/run-$round.json" \
    swift run \
      --package-path "$ROOT/app" \
      --scratch-path "$ROOT/.build" \
      MuseLoopChecks --startup-perf
  echo
done

python3 - "$OUT_DIR" "$ROUNDS" << 'PYEOF'
import json
import os
import statistics
import sys

out_dir, rounds = sys.argv[1], int(sys.argv[2])
rows = []
for index in range(1, rounds + 1):
    path = os.path.join(out_dir, "run-%d.json" % index)
    if not os.path.exists(path):
        continue
    with open(path) as handle:
        rows.append(json.load(handle))

if not rows:
    print("没有可用的测量结果")
    raise SystemExit(0)

skipped = [row for row in rows if row.get("startup_ms") is None]
if skipped:
    print("有 %d 轮没测到启动耗时（真实依赖不在场，已在检查里显式 SKIP）：" % len(skipped))
    for row in skipped:
        print("  - " + "；".join(row.get("notes") or []))
    print()

def line(label, getter):
    samples = [getter(row) for row in rows]
    samples = [value for value in samples if value is not None]
    if not samples:
        print("%-28s 无数据" % label)
        return
    print("%-28s 中位 %-10.2f  最小 %-10.2f  最大 %-10.2f  （n=%d）"
          % (label, statistics.median(samples), min(samples), max(samples), len(samples)))

print("==> 轮次摘要（%d 轮）" % len(rows))
line("启动耗时 ms", lambda row: row["startup_ms"])
line("窗口可见耗时 ms", lambda row: row["window_ms"])
line("常驻内存 中位 MB", lambda row: row["footprint_idle_median_mb"])
line("常驻内存 最小 MB", lambda row: row["footprint_idle_min_mb"])
line("常驻内存 峰值 MB", lambda row: row["footprint_idle_max_mb"])
line("外部 RSS 中位 MB", lambda row: row["rss_idle_median_mb"])
line("外部 RSS 峰值 MB", lambda row: row["rss_idle_max_mb"])
line("常驻内存 采样次数", lambda row: row["footprint_samples"])
line("外部 RSS 采样次数", lambda row: row["rss_samples"])
