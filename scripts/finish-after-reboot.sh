#!/bin/zsh
# 机器重启后一键收尾：确认构建恢复 → 重新打包并替换桌面 App → 拉起 daemon → 跑 #53 的验收 → 全量检查。
# 用法：cd ~/Desktop/museloop-app && ./scripts/finish-after-reboot.sh
#
# 退出码约定：任何一步失败都以非 0 退出，并且失败原因原样打印出来。
# 管道一律不用于关键步骤（| tail 会吃掉退出码），关键输出先落日志文件再回显末尾几行。
set -e
set -o pipefail
cd "$(dirname "$0")/.."

# 打包产物里的 App 二进制：第 2.5 步用它拉起 daemon，第 3、4 步的检查也用它。
PACKAGED_APP="$PWD/.build/package/MuseLoop.app"
APP_BINARY="$PACKAGED_APP/Contents/MacOS/MuseLoop"
# 显式指向打包产物，避免检查自己去猜构建目录（946f4f0 的自动定位只在没有这个变量时生效）。
export MUSELOOP_APP_BINARY="$APP_BINARY"

# 超时上限（秒）。超时按失败处理，不会让脚本挂死。
BUILD_TIMEOUT=600
SELF_CHECK_TIMEOUT=120
FULL_CHECK_TIMEOUT=1800
DAEMON_WAIT_SECONDS=60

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

echo "== 1) 确认构建恢复（最多等 $BUILD_TIMEOUT 秒） =="
BUILD_LOG="$(mktemp -t museloop-build)"
# 用「|| rc=$?」拿真实退出码：不能写成「if ! cmd; then rc=$?」，那样取到的是「!」的状态，恒为 0。
build_rc=0
run_with_timeout "$BUILD_TIMEOUT" swift build --package-path app --scratch-path .build --product MuseLoop >"$BUILD_LOG" 2>&1 || build_rc=$?
if [ "$build_rc" = "0" ]; then
  tail -3 "$BUILD_LOG"
else
  echo "--- 构建输出（末尾 10 行） ---"
  tail -10 "$BUILD_LOG"
  if [ "$build_rc" = "124" ]; then
    echo "!! 构建超时（$BUILD_TIMEOUT 秒）：SwiftTermBuildInfoPlugin 死锁。"
    echo "   先换一个干净的 scratch 目录重试（例：把 .build 整个挪走再重跑本脚本），"
    echo "   换干净目录后仍然卡住，再重启机器。"
  else
    echo "!! 构建失败（退出码 $build_rc），先修构建再跑本脚本"
  fi
  exit "$build_rc"
fi

echo "== 2) 重新打包并替换桌面 App =="
PACKAGE_LOG="$(mktemp -t museloop-package)"
# 打包失败必须以非 0 退出：不能用「| tail -3」，管道会把退出码吃掉。
package_rc=0
./scripts/package-app.sh >"$PACKAGE_LOG" 2>&1 || package_rc=$?
tail -3 "$PACKAGE_LOG"
if [ "$package_rc" != "0" ]; then
  echo "!! 打包失败（退出码 $package_rc），桌面 App 未替换"
  echo "--- 打包输出（末尾 20 行） ---"
  tail -20 "$PACKAGE_LOG"
  exit "$package_rc"
fi
find ~/Desktop -maxdepth 1 -name 'MuseLoop.app' -delete 2>/dev/null || true
cp -R "$PACKAGED_APP" ~/Desktop/MuseLoop.app
echo "已替换 ~/Desktop/MuseLoop.app（$(du -sh ~/Desktop/MuseLoop.app | cut -f1)）"

echo "== 2.5) 确保 cao-server 与 hc 在跑 =="
# 探活口径（全脚本只有这一处，cao 与 hc 各自只有一个判定函数）：
#  - cao-server：curl 一定要带 --noproxy '*'，否则本机 Clash 代理(127.0.0.1:7897)会把
#    127.0.0.1 的请求也代理走，探活结果不可信；而且只看 HTTP 200 不够，必须解析响应体里
#    status == "ok"，否则 daemon 半死时会被误判成健康。
#  - hc：只用 $HC_BIN 这一个客户端。优先用打包产物自带的（App 就是用它带的这份连 daemon），
#    没有再回落 PATH 上安装的。全脚本不再出现第二份 hc 口径。
HC_BIN="$PACKAGED_APP/Contents/Resources/bin/hc"
if [ ! -x "$HC_BIN" ]; then
  HC_BIN="$(command -v hc 2>/dev/null || true)"
fi
echo "探活客户端：HC_BIN=$HC_BIN"

cao_healthy() {
  local body
  body="$(curl -fsS --noproxy '*' --max-time 5 http://127.0.0.1:9889/health 2>/dev/null)" || return 1
  printf '%s' "$body" | python3 -c '
import json, sys
raw = sys.stdin.read().strip()
try:
    data = json.loads(raw)
    ok = str(data.get("status", "")).lower() == "ok"
except Exception:
    ok = raw.lower() == "ok"
sys.exit(0 if ok else 1)
' 2>/dev/null
}

hc_healthy() {
  [ -n "$HC_BIN" ] && [ -x "$HC_BIN" ] || return 1
  "$HC_BIN" server status >/dev/null 2>&1
}

daemons_healthy() { cao_healthy && hc_healthy; }

# LaunchAgent 是否已经加载到 launchd（用来区分「用户原本就在跑」和「本次脚本拉起来的」）。
launch_agent_loaded() {
  /bin/launchctl print "gui/$(id -u)/$1" >/dev/null 2>&1
}

ensure_running() {
  if daemons_healthy; then
    echo "cao-server 与 hc 已在跑，跳过拉起"
    return 0
  fi

  # 记录拉起之前的状态：已经加载的 LaunchAgent 是用户自己就在跑的，不能被我们停掉。
  local pre_cao=0 pre_hc=0
  launch_agent_loaded com.musey.museloop.cao-server && pre_cao=1
  launch_agent_loaded com.musey.museloop.herdr-core && pre_hc=1
  echo "拉起前状态：cao-server 已加载=$pre_cao，herdr-core 已加载=$pre_hc"

  if [ ! -x "$APP_BINARY" ]; then
    echo "!! 找不到打包产物里的 App 二进制：$APP_BINARY"
    return 1
  fi
  echo "用打包产物拉起 daemon：$APP_BINARY --daemon-check"
  # --daemon-check 的失败原因必须原样打出来：不能用「|| echo」把原因吃掉。
  DAEMON_LOG="$(mktemp -t museloop-daemoncheck)"
  local daemon_rc=0
  "$APP_BINARY" --daemon-check >"$DAEMON_LOG" 2>&1 || daemon_rc=$?
  if [ "$daemon_rc" = "0" ]; then
    tail -3 "$DAEMON_LOG"
  else
    echo "!! --daemon-check 返回非 0（退出码 $daemon_rc），原因原文："
    cat "$DAEMON_LOG"
  fi

  daemon_ok=0
  waited=0
  while [ "$waited" -lt "$DAEMON_WAIT_SECONDS" ]; do
    if daemons_healthy; then
      daemon_ok=1
      break
    fi
    sleep 2
    waited=$((waited + 2))
  done
  if [ "$daemon_ok" = "1" ]; then
    echo "cao-server 与 hc 已就绪"
    return 0
  fi

  echo "!! daemon 没能就绪。现场信息："
  echo "   cao-server /health：$(curl -fsS --noproxy '*' --max-time 5 http://127.0.0.1:9889/health 2>&1 || echo '(取不到)')"
  echo "   hc server status：$($HC_BIN server status 2>&1 | head -5 || echo '(取不到)')"

  # 只有「本次拉起之前没有加载过」的 LaunchAgent 才是我们自己带起来的，
  # 探活确实失败时才可以停掉它；用户原本就在跑的 daemon 一律不动。
  if [ "$pre_cao" = "0" ] && launch_agent_loaded com.musey.museloop.cao-server; then
    echo "停掉本次拉起但没起来的 cao-server LaunchAgent（原本没在跑，可以安全回滚）"
    /bin/launchctl bootout "gui/$(id -u)/com.musey.museloop.cao-server" 2>&1 || true
  else
    echo "保留 com.musey.museloop.cao-server：不是本次拉起后才出现的（原本已加载或当前未加载），不擅自停"
  fi
  if [ "$pre_hc" = "0" ] && launch_agent_loaded com.musey.museloop.herdr-core; then
    echo "停掉本次拉起但没起来的 herdr-core LaunchAgent（原本没在跑，可以安全回滚）"
    /bin/launchctl bootout "gui/$(id -u)/com.musey.museloop.herdr-core" 2>&1 || true
  else
    echo "保留 com.musey.museloop.herdr-core：不是本次拉起后才出现的（原本已加载或当前未加载），不擅自停"
  fi

  echo "!! 下一步可以手动做："
  echo "   1) 拉起：$APP_BINARY --daemon-check"
  echo "   2) 看 cao-server：curl -s --noproxy '*' http://127.0.0.1:9889/health"
  echo "   3) 看 hc：$HC_BIN server status"
  return 1
}

ensure_running || exit 1

echo "== 3) 跑 #53 的验收：App 自检的终端输入与断线重连，各连续 3 次全绿 =="
if [ ! -x "$APP_BINARY" ]; then
  echo "!! 找不到打包产物里的 App 二进制：$APP_BINARY"
  exit 1
fi
# #53 说的是 App 自己的自检开关（MuseLoop 二进制），不是 MuseLoopChecks 那套 runner 的检查。
# 任何一次没过就停：跑满 3 次才叫「连续 3 次全绿」。
# 每次调用都有超时上限：卡住按失败处理，不让脚本挂死。
run_app_self_check() {
  local flag="$1" log="$2" rc=0
  run_with_timeout "$SELF_CHECK_TIMEOUT" "$APP_BINARY" "$flag" >"$log" 2>&1 || rc=$?
  if [ "$rc" = "0" ]; then
    tail -3 "$log"
    return 0
  fi
  tail -5 "$log"
  if [ "$rc" = "124" ]; then
    echo "!! $flag 超时（$SELF_CHECK_TIMEOUT s），按失败处理"
  else
    echo "!! $flag 没通过（退出码 $rc）"
  fi
  return 1
}
CHECK_LOG="$(mktemp -t museloop-selfcheck)"
for i in 1 2 3; do
  echo "--- 第 $i 次 ---"
  run_app_self_check --terminal-input-check "$CHECK_LOG" || exit 1
  run_app_self_check --terminal-reconnect-check "$CHECK_LOG" || exit 1
done

echo "== 4) 全量检查（应仍是 259 通过 / 2 跳过 / 0 失败） =="
# 不再用 swift run 跑全量：swift run 会重新走 SwiftPM 插件流程，正是 SwiftTermBuildInfoPlugin
# 死锁的那条路，而且原来没有超时。这里直接跑已经构建好的 MuseLoopChecks 二进制，并加超时上限。
CHECKS_BINARY=""
for candidate in \
  .build/debug/MuseLoopChecks \
  .build/arm64-apple-macosx/debug/MuseLoopChecks \
  .build/release/MuseLoopChecks \
  .build/arm64-apple-macosx/release/MuseLoopChecks; do
  if [ -x "$candidate" ]; then
    CHECKS_BINARY="$candidate"
    break
  fi
done
if [ -z "$CHECKS_BINARY" ]; then
  CHECKS_BINARY="$(find .build -maxdepth 4 -type f -name 'MuseLoopChecks' -perm -u+x 2>/dev/null | head -1)"
fi
if [ -z "$CHECKS_BINARY" ]; then
  echo "没找到已构建好的 MuseLoopChecks，先构建它（最多等 $BUILD_TIMEOUT 秒）"
  echo "提示：swift build 走 SwiftPM 插件流程，若卡住请换一个干净的 scratch 目录。"
  CHECKS_BUILD_LOG="$(mktemp -t museloop-checks-build)"
  checks_build_rc=0
  run_with_timeout "$BUILD_TIMEOUT" swift build --package-path app --scratch-path .build --product MuseLoopChecks >"$CHECKS_BUILD_LOG" 2>&1 || checks_build_rc=$?
  tail -10 "$CHECKS_BUILD_LOG"
  if [ "$checks_build_rc" != "0" ]; then
    echo "!! 构建 MuseLoopChecks 失败（退出码 $checks_build_rc）"
    exit "$checks_build_rc"
  fi
  for candidate in \
    .build/debug/MuseLoopChecks \
    .build/arm64-apple-macosx/debug/MuseLoopChecks \
    .build/release/MuseLoopChecks \
    .build/arm64-apple-macosx/release/MuseLoopChecks; do
    if [ -x "$candidate" ]; then
      CHECKS_BINARY="$candidate"
      break
    fi
  done
fi
if [ -z "$CHECKS_BINARY" ]; then
  echo "!! 构建后仍然找不到 MuseLoopChecks 二进制"
  exit 1
fi
echo "跑全量检查：$CHECKS_BINARY（上限 $FULL_CHECK_TIMEOUT s）"
CHECKS_LOG="$(mktemp -t museloop-checks)"
checks_rc=0
run_with_timeout "$FULL_CHECK_TIMEOUT" "$CHECKS_BINARY" >"$CHECKS_LOG" 2>&1 || checks_rc=$?
tail -3 "$CHECKS_LOG"
if [ "$checks_rc" != "0" ]; then
  echo "!! 全量检查失败（退出码 $checks_rc）"
  if [ "$checks_rc" = "124" ]; then
    echo "   全量检查超时（$FULL_CHECK_TIMEOUT s）"
  fi
  echo "--- 全量检查输出（末尾 30 行） ---"
  tail -30 "$CHECKS_LOG"
  exit "$checks_rc"
fi

echo "== 收尾说明 =="
echo "- 桌面 App 已换成带标题修复的构建"
echo "- #53 若三次全绿，把 fix/53-flaky-checks 合进 integration/v1 与 dev 再关票"
echo "- 22 条人工真点清单：docs/reference/screenshot-comparison.md"
