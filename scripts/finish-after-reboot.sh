#!/bin/zsh
# 机器重启后一键收尾：确认构建恢复 → 重新打包并替换桌面 App → 拉起 daemon → 跑 #53 的验收 → 全量检查。
# 用法：cd ~/Desktop/museloop-app && ./scripts/finish-after-reboot.sh
set -e
cd "$(dirname "$0")/.."

# 打包产物里的 App 二进制：第 2.5 步用它拉起 daemon，第 3、4 步的检查也用它。
PACKAGED_APP="$PWD/.build/package/MuseLoop.app"
APP_BINARY="$PACKAGED_APP/Contents/MacOS/MuseLoop"
# 显式指向打包产物，避免检查自己去猜构建目录（946f4f0 的自动定位只在没有这个变量时生效）。
export MUSELOOP_APP_BINARY="$APP_BINARY"

# 超时包装：本机没有 timeout / gtimeout（macOS 默认不带 coreutils），
# 用 python3 起子进程（独立进程组），到点整组杀掉：先 SIGTERM，5 秒后 SIGKILL。
# 超时返回 124，命令自己的退出码原样返回。
run_with_timeout() {
  local seconds="$1"; shift
  python3 - "$seconds" "$@" <<'PY'
import os, signal, subprocess, sys

seconds = float(sys.argv[1])
cmd = sys.argv[2:]
if not cmd:
    print("用法: run_with_timeout <秒数> <命令...>", file=sys.stderr)
    sys.exit(2)

try:
    # start_new_session=True 让子进程自成进程组，超时时能连它自己起的子孙一起杀掉。
    proc = subprocess.Popen(cmd, start_new_session=True, stdin=subprocess.DEVNULL)
except FileNotFoundError as exc:
    print("找不到命令：%s" % exc, file=sys.stderr)
    sys.exit(127)

try:
    sys.exit(proc.wait(timeout=seconds))
except subprocess.TimeoutExpired:
    print("超时 %ss，中断：%s" % (seconds, " ".join(cmd)), file=sys.stderr)
    for sig in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(os.getpgid(proc.pid), sig)
        except (ProcessLookupError, PermissionError):
            break
        try:
            proc.wait(timeout=5)
            break
        except subprocess.TimeoutExpired:
            continue
    sys.exit(124)
PY
}

if ! command -v python3 >/dev/null 2>&1; then
  echo "!! 本机没有 python3，无法做超时控制，先装 python3 再跑本脚本"; exit 1
fi

echo "== 1) 确认构建恢复（最多等 600 秒） =="
BUILD_LOG="$(mktemp -t museloop-build)"
if run_with_timeout 600 swift build --package-path app --scratch-path .build --product MuseLoop >"$BUILD_LOG" 2>&1; then
  tail -3 "$BUILD_LOG"
else
  rc=$?
  echo "--- 构建输出（末尾 10 行） ---"
  tail -10 "$BUILD_LOG"
  if [ "$rc" = "124" ]; then
    echo "!! 构建超时（600 秒）：SwiftTermBuildInfoPlugin 死锁。"
    echo "   先换一个干净的 scratch 目录重试（例：把 .build 整个挪走再重跑本脚本），"
    echo "   换干净目录后仍然卡住，再重启机器。"
  else
    echo "!! 构建失败（退出码 $rc），先修构建再跑本脚本"
  fi
  exit 1
fi

echo "== 2) 重新打包并替换桌面 App =="
./scripts/package-app.sh | tail -3
find ~/Desktop -maxdepth 1 -name 'MuseLoop.app' -delete 2>/dev/null || true
cp -R "$PACKAGED_APP" ~/Desktop/MuseLoop.app
echo "已替换 ~/Desktop/MuseLoop.app（$(du -sh ~/Desktop/MuseLoop.app | cut -f1)）"

echo "== 2.5) 确保 cao-server 与 hc 在跑 =="
# 探活：cao 看 /health，hc 看 server status 的退出码。都正常就跳过，不去动正在跑的 daemon。
cao_healthy() { curl -fsS --max-time 5 http://127.0.0.1:9889/health >/dev/null 2>&1; }
hc_healthy() { hc server status >/dev/null 2>&1; }

if cao_healthy && hc_healthy; then
  echo "cao-server 与 hc 已在跑，跳过拉起"
else
  if [ ! -x "$APP_BINARY" ]; then
    echo "!! 找不到打包产物里的 App 二进制：$APP_BINARY"
    exit 1
  fi
  echo "用打包产物拉起 daemon：$APP_BINARY --daemon-check"
  "$APP_BINARY" --daemon-check || echo "（--daemon-check 没返回 0，继续等健康）"
  daemon_ok=0
  for i in {1..30}; do
    if cao_healthy && hc_healthy; then
      daemon_ok=1
      break
    fi
    sleep 2
  done
  if [ "$daemon_ok" != "1" ]; then
    echo "!! daemon 没能就绪。下一步可以手动做："
    echo "   1) 拉起：$APP_BINARY --daemon-check"
    echo "   2) 看 cao-server：curl -s http://127.0.0.1:9889/health"
    echo "   3) 看 hc：hc server status"
    exit 1
  fi
  echo "cao-server 与 hc 已就绪"
fi

echo "== 3) 跑 #53 的验收：App 自检的终端输入与断线重连，各连续 3 次全绿 =="
if [ ! -x "$APP_BINARY" ]; then
  echo "!! 找不到打包产物里的 App 二进制：$APP_BINARY"
  exit 1
fi
# #53 说的是 App 自己的自检开关（MuseLoop 二进制），不是 MuseLoopChecks 那套 runner 的检查。
# 任何一次没过就停：跑满 3 次才叫「连续 3 次全绿」。
run_app_self_check() {
  local flag="$1" log="$2"
  if "$APP_BINARY" "$flag" >"$log" 2>&1; then
    tail -3 "$log"
    return 0
  fi
  tail -5 "$log"
  echo "!! $flag 没通过（退出码非 0）"
  return 1
}
CHECK_LOG="$(mktemp -t museloop-selfcheck)"
for i in 1 2 3; do
  echo "--- 第 $i 次 ---"
  run_app_self_check --terminal-input-check "$CHECK_LOG" || exit 1
  run_app_self_check --terminal-reconnect-check "$CHECK_LOG" || exit 1
done

echo "== 4) 全量检查（应仍是 259 通过 / 2 跳过 / 0 失败） =="
swift run --package-path app --scratch-path .build MuseLoopChecks 2>&1 | tail -3

echo "== 收尾说明 =="
echo "- 桌面 App 已换成带标题修复的构建"
echo "- #53 若三次全绿，把 fix/53-flaky-checks 合进 integration/v1 与 dev 再关票"
echo "- 22 条人工真点清单：docs/reference/screenshot-comparison.md"
