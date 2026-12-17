#!/usr/bin/env bash
# 终端流性能基线（票 #17）。
#
# 连真实 cao-server 的真实 terminal WebSocket，量三件事：
#   - 帧率：服务端每秒推多少帧；
#   - 输入到画面的延迟：把输入送出去到画面上出现，差多少毫秒；
#   - 内存：基准进程（客户端，走真渲染器）的常驻内存。
# 另外记大量输出场景（改窗口尺寸、清屏、粘贴、真 agent 跑命令）的数字。
#
# 用法：scripts/terminal-perf.sh [轮数]   默认 3 轮，同一组输入重复跑，看波动。
# 每轮的原始数字写到 .build/perf/run-N.json，轮次摘要打在最后。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROUNDS="${1:-3}"
OUT_DIR="${MUSELOOP_PERF_OUT_DIR:-$ROOT/.build/perf}"

mkdir -p "$OUT_DIR"

for round in $(seq 1 "$ROUNDS"); do
  echo "==> 第 $round 轮 / 共 $ROUNDS 轮"
  MUSELOOP_PERF_JSON="$OUT_DIR/run-$round.json" \
    swift run \
      --package-path "$ROOT/app" \
      --scratch-path "$ROOT/.build" \
      MuseLoopChecks --terminal-perf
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


def values(key):
    return [row[key] for row in rows if row.get(key) is not None]


def line(label, getter):
    samples = [getter(row) for row in rows]
    samples = [value for value in samples if value is not None]
    if not samples:
        print("%-28s 无数据" % label)
        return
    print("%-28s 中位 %-10.2f  最小 %-10.2f  最大 %-10.2f  （n=%d）"
          % (label, statistics.median(samples), min(samples), max(samples), len(samples)))


print("==> 轮次摘要（%d 轮）" % len(rows))
line("逐键输入 帧/秒", lambda row: row["active"]["frames_per_second"])
line("逐键输入 字节/秒", lambda row: row["active"]["bytes_per_second"])
line("单帧平均字节", lambda row: row["active"]["mean_frame_bytes"])
line("输入→画面 中位延迟 ms", lambda row: statistics.median(row["render_latency_ms"]))
line("输入→画面 最大延迟 ms", lambda row: max(row["render_latency_ms"]))
line("内存 起始 MB", lambda row: row["memory_baseline_bytes"] / 1024 / 1024)
line("内存 峰值 MB", lambda row: row["memory_peak_bytes"] / 1024 / 1024)
line("大量输出：改尺寸 字节", lambda row: row["resize_storm"]["bytes"])
line("大量输出：改尺寸 帧/秒", lambda row: row["resize_storm"]["frames_per_second"])
line("大量输出：粘贴 64KB 字节", lambda row: row["paste"]["bytes"])
if rows[0].get("agent_heavy"):
    line("大量输出：真 agent 字节", lambda row: row["agent_heavy"]["bytes"])
    line("大量输出：真 agent 帧/秒", lambda row: row["agent_heavy"]["frames_per_second"])
PYEOF
