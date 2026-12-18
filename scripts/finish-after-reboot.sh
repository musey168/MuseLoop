#!/bin/zsh
# 机器重启后一键收尾：确认构建恢复 → 重新打包并替换桌面 App → 拉起 daemon → 跑终端自检 → 全量检查。
# 用法：cd ~/Desktop/museloop-app && ./scripts/finish-after-reboot.sh
#
# 退出码约定：任何一步失败都以非 0 退出，并且失败原因原样打印出来。
# 管道一律不用于关键步骤（| tail 会吃掉退出码），关键输出先落日志文件再回显末尾几行。
# 所有会卡死的外部命令（swift build / 打包 / daemon-check / 自检 / 全量检查）都带超时上限。
# 脚本退出时（正常或失败）都清掉自己建的临时文件。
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
# 打包脚本内部会跑两次 swift build（正是插件死锁那条路），上限要给得比单次构建大。
PACKAGE_TIMEOUT=1800
DAEMON_CHECK_TIMEOUT=120
SELF_CHECK_TIMEOUT=120
FULL_CHECK_TIMEOUT=1800
DAEMON_WAIT_SECONDS=60
# 探活用的小命令（curl / hc）也要有上限，免得探活本身卡住把脚本拖死。
HEALTH_PROBE_TIMEOUT=15
SHOW_BIN_PATH_TIMEOUT=120

# 临时文件登记册：脚本退出时统一清掉（正常路径与失败路径都走 EXIT trap）。
# 失败时日志要留着：现场信息比事后重跑有用，所以失败路径先调 keep_logs 再退出。
TMP_FILES=()
TMP_DIRS=()
KEEP_LOGS=0
track_file() { TMP_FILES+=("$1"); }
track_dir() { TMP_DIRS+=("$1"); }

# 失败时调它：日志不删，并把路径打出来。
keep_logs() {
  KEEP_LOGS=1
  local p
  echo "日志保留在下面这些路径（失败现场，方便事后查）："
  for p in "${TMP_FILES[@]}"; do
    [ -n "$p" ] && [ -e "$p" ] && echo "   $p"
  done
}

cleanup() {
  local p
  # 成功路径删日志；失败路径（keep_logs 调过）留着。
  if [ "$KEEP_LOGS" = "0" ]; then
    for p in "${TMP_FILES[@]}"; do
      [ -n "$p" ] && [ -e "$p" ] && rm -f "$p"
    done
  fi
  # 桌面上的临时目录（暂存/回滚用的 App 副本）不管成功失败都要清。
  for p in "${TMP_DIRS[@]}"; do
    [ -n "$p" ] && [ -e "$p" ] && rm -rf "$p"
  done
  return 0
}
# INT/TERM 必须自己退出：zsh 里只装 cleanup 的话，Ctrl-C 清理完还会继续往下跑。
# 中断也是一次失败现场：先 keep_logs 再退出，别把日志一起删掉。
trap cleanup EXIT
trap 'keep_logs; cleanup; exit 130' INT
trap 'keep_logs; cleanup; exit 143' TERM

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
track_file "$BUILD_LOG"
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
    echo "   换干净目录后仍然卡住，就再把 .build/<arch>/debug/ModuleCache 也清掉"
    echo "   （pcm 里写死了旧路径）；不用重启机器（.build 重启后还在）。"
  else
    echo "!! 构建失败（退出码 $build_rc），先修构建再跑本脚本"
  fi
  keep_logs
  exit "$build_rc"
fi

echo "== 2) 重新打包并替换桌面 App（最多等 $PACKAGE_TIMEOUT 秒） =="
PACKAGE_LOG="$(mktemp -t museloop-package)"
track_file "$PACKAGE_LOG"
# 打包脚本内部会跑两次 swift build（插件死锁那条路），所以这里必须带超时；
# 打包失败也必须以非 0 退出：不能用「| tail -3」，管道会把退出码吃掉。
package_rc=0
run_with_timeout "$PACKAGE_TIMEOUT" ./scripts/package-app.sh >"$PACKAGE_LOG" 2>&1 || package_rc=$?
tail -3 "$PACKAGE_LOG"
if [ "$package_rc" != "0" ]; then
  if [ "$package_rc" = "124" ]; then
    echo "!! 打包超时（$PACKAGE_TIMEOUT 秒）：多半又是 SwiftTermBuildInfoPlugin 死锁。"
    echo "   先换一个干净的 scratch 目录再重跑本脚本。"
  else
    echo "!! 打包失败（退出码 $package_rc），桌面 App 未替换"
  fi
  echo "--- 打包输出（末尾 20 行） ---"
  tail -20 "$PACKAGE_LOG"
  keep_logs
  exit "$package_rc"
fi

# 替换桌面 App：先拷到临时名，拷成功再一步换过去。
# 不再「先删后拷」——那样一旦拷贝失败，用户手上就没有可运行的 App 了。
DESKTOP_APP="$HOME/Desktop/MuseLoop.app"
STAGED_APP="$HOME/Desktop/.MuseLoop.app.staged.$$"
PREVIOUS_APP="$HOME/Desktop/.MuseLoop.app.previous.$$"
track_dir "$STAGED_APP"
track_dir "$PREVIOUS_APP"
staged_rc=0
cp -R "$PACKAGED_APP" "$STAGED_APP" || staged_rc=$?
if [ "$staged_rc" != "0" ]; then
  echo "!! 拷贝到临时目录失败（退出码 $staged_rc），桌面 App 保持原样"
  keep_logs
  exit "$staged_rc"
fi
if [ -d "$DESKTOP_APP" ]; then
  mv "$DESKTOP_APP" "$PREVIOUS_APP"
fi
swap_rc=0
mv "$STAGED_APP" "$DESKTOP_APP" || swap_rc=$?
if [ "$swap_rc" != "0" ]; then
  echo "!! 替换桌面 App 失败（退出码 $swap_rc），尝试还原旧的那份"
  if [ -d "$PREVIOUS_APP" ]; then
    mv "$PREVIOUS_APP" "$DESKTOP_APP"
  fi
  keep_logs
  exit "$swap_rc"
fi
if [ -d "$PREVIOUS_APP" ]; then
  # 旧的那份挪进废纸篓，方便反悔。
  mv "$PREVIOUS_APP" "$HOME/.Trash/MuseLoop.app.previous.$(date +%s)" 2>/dev/null || true
fi
echo "已替换 ~/Desktop/MuseLoop.app（$(du -sh "$DESKTOP_APP" | cut -f1)）"

echo "== 2.5) 确保 cao-server 与 hc 在跑 =="
# 探活口径（全脚本只有这一处，cao 与 hc 各自只有一个判定函数）：
#  - cao-server：curl 一定要带 --noproxy '*'，否则本机 Clash 代理(127.0.0.1:7897)会把
#    127.0.0.1 的请求也代理走，探活结果不可信；而且只看 HTTP 200 不够，必须解析响应体里
#    status == "ok"，否则 daemon 半死时会被误判成健康。
#  - hc：跟 App 对齐——用「安装位置的 hc」优先（App 里明确写了：herdr-core 启动要用到 hc 旁边的
#    App 包资源，光把可执行文件拷进 App 里起不来，所以自带那份只作兜底），
#    探活命令也用 App 的那条：hc server status --json。
# 两个探活命令都带超时上限，探活本身卡住也不能把脚本拖死。
HC_BIN="$(command -v hc 2>/dev/null || true)"
if [ -z "$HC_BIN" ] || [ ! -x "$HC_BIN" ]; then
  HC_BIN="$PACKAGED_APP/Contents/Resources/bin/hc"
fi
echo "探活客户端：HC_BIN=$HC_BIN"

# 下面两个函数是全脚本唯一的探活口径；它们把最近一次的原始输出留在变量里，
# 失败现场信息直接用这份输出，不再另外写第二套 curl/hc 探活命令。
CAO_HEALTH_OUTPUT="(还没探活)"
HC_STATUS_OUTPUT="(还没探活)"
HC_STATUS_STDERR=""
# hc 的 stderr 单独落一个文件：反复探活时复用同一个，别每次探活都留一个新临时文件。
HC_STDERR_FILE="$(mktemp -t museloop-hc-stderr)"
track_file "$HC_STDERR_FILE"

cao_healthy() {
  local body
  body="$(curl -fsS --noproxy '*' --max-time 5 http://127.0.0.1:9889/health 2>/dev/null)" || {
    CAO_HEALTH_OUTPUT="(取不到)"
    return 1
  }
  CAO_HEALTH_OUTPUT="$body"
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
  if [ -z "$HC_BIN" ] || [ ! -x "$HC_BIN" ]; then
    HC_STATUS_OUTPUT="(找不到 hc)"
    return 1
  fi
  # 跑一次就够：输出留作现场信息，退出码就是判定依据。探活带超时。
  local out rc=0
  # stdout 捕获，stderr 单独落文件：现场信息里要能看到 hc 自己失败的原因。
  # 超时包装器自己的提示（"超时 Ns，中断：…"）不算 hc 的输出，摘掉再展示。
  : > "$HC_STDERR_FILE"
  out="$(run_with_timeout "$HEALTH_PROBE_TIMEOUT" "$HC_BIN" server status --json 2>"$HC_STDERR_FILE")" || rc=$?
  HC_STATUS_OUTPUT="$(printf '%s' "$out" | head -3)"
  HC_STATUS_STDERR="$(grep -v '^超时 ' "$HC_STDERR_FILE" | head -5 || true)"
  if [ "$rc" = "124" ]; then
    HC_STATUS_STDERR="(hc 探活超时 ${HEALTH_PROBE_TIMEOUT}s)${HC_STATUS_STDERR:+；$HC_STATUS_STDERR}"
  fi
  return $rc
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
  # --daemon-check 也要带超时：它会去拉 daemon，卡住不能让脚本挂死。
  # 它的失败原因必须原样打出来：不能用「|| echo」把原因吃掉。
  DAEMON_LOG="$(mktemp -t museloop-daemoncheck)"
  track_file "$DAEMON_LOG"
  local daemon_rc=0
  run_with_timeout "$DAEMON_CHECK_TIMEOUT" "$APP_BINARY" --daemon-check >"$DAEMON_LOG" 2>&1 || daemon_rc=$?
  if [ "$daemon_rc" = "0" ]; then
    tail -3 "$DAEMON_LOG"
  elif [ "$daemon_rc" = "124" ]; then
    echo "!! --daemon-check 超时（$DAEMON_CHECK_TIMEOUT s），最后输出："
    cat "$DAEMON_LOG"
  else
    echo "!! --daemon-check 返回非 0（退出码 $daemon_rc），原因原文："
    cat "$DAEMON_LOG"
  fi

  local daemon_ok=0 waited=0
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

  # 现场信息直接用上面那两个唯一口径留下的输出，不再内联第二套探活命令。
  echo "!! daemon 没能就绪。现场信息："
  echo "   cao-server /health：$CAO_HEALTH_OUTPUT"
  echo "   hc server status --json：$HC_STATUS_OUTPUT"
  if [ -n "$HC_STATUS_STDERR" ]; then
    echo "   hc stderr：$HC_STATUS_STDERR"
  fi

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
  echo "   3) 看 hc：$HC_BIN server status --json"
  return 1
}

ensure_running || { keep_logs; exit 1; }

echo "== 3) 终端输入与断线重连自检，各连续 3 次全绿 =="
if [ ! -x "$APP_BINARY" ]; then
  echo "!! 找不到打包产物里的 App 二进制：$APP_BINARY"
  keep_logs
  exit 1
fi
# 用的是 App 自己的自检开关（MuseLoop 二进制），不是 MuseLoopChecks 那套 runner 的检查。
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
track_file "$CHECK_LOG"
for i in 1 2 3; do
  echo "--- 第 $i 次 ---"
  run_app_self_check --terminal-input-check "$CHECK_LOG" || { keep_logs; exit 1; }
  run_app_self_check --terminal-reconnect-check "$CHECK_LOG" || { keep_logs; exit 1; }
done

echo "== 4) 全量检查 =="
# 不用 swift run 跑全量：swift run 会重新走 SwiftPM 插件流程，正是 SwiftTermBuildInfoPlugin
# 死锁的那条路，而且原来没有超时。这里先带超时把 MuseLoopChecks 构建出来（保证是当前代码的
# 结果，不会命中 .build 里上次留下的旧二进制），再直接跑那个二进制，同样带超时上限。
# 注意：Package.swift 的 products 里只有 MuseLoop 与 MuseLoopKit，MuseLoopChecks 是 executableTarget，
# 所以构建它要用 --target，不是 --product。
CHECKS_BUILD_LOG="$(mktemp -t museloop-checks-build)"
track_file "$CHECKS_BUILD_LOG"
checks_build_rc=0
run_with_timeout "$BUILD_TIMEOUT" swift build --package-path app --scratch-path .build --target MuseLoopChecks >"$CHECKS_BUILD_LOG" 2>&1 || checks_build_rc=$?
tail -10 "$CHECKS_BUILD_LOG"
if [ "$checks_build_rc" != "0" ]; then
  if [ "$checks_build_rc" = "124" ]; then
    echo "!! 构建 MuseLoopChecks 超时（$BUILD_TIMEOUT 秒），换一个干净的 scratch 目录再试"
  else
    echo "!! 构建 MuseLoopChecks 失败（退出码 $checks_build_rc）"
  fi
  keep_logs
  exit "$checks_build_rc"
fi
# 用 SwiftPM 自己报的产物目录定位二进制（package-app.sh 也这么做），不写死架构名。
# 不用「命令替换 + 管道」：set -e + pipefail 下管道一失败整条命令就失败，脚本会静默退出，
# 后面的兜底路径根本走不到。这里先整体收下输出，再取最后一行。
# 只收 stdout（不写 2>&1）：警告和错误信息不要混进来；而且最后一行必须是以 / 开头的
# 绝对路径才认，否则说明 stdout 里混进了别的东西，走下面的 candidate 兜底。
BIN_DIR=""
show_bin_out=""
show_bin_rc=0
show_bin_out="$(run_with_timeout "$SHOW_BIN_PATH_TIMEOUT" swift build --package-path app --scratch-path .build --show-bin-path)" || show_bin_rc=$?
if [ "$show_bin_rc" = "0" ] && [ -n "$show_bin_out" ]; then
  bin_last="${show_bin_out##*$'\n'}"
  case "$bin_last" in
    /*) BIN_DIR="$bin_last" ;;
  esac
fi
CHECKS_BINARY=""
if [ -n "$BIN_DIR" ] && [ -x "$BIN_DIR/MuseLoopChecks" ]; then
  CHECKS_BINARY="$BIN_DIR/MuseLoopChecks"
else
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
  echo "!! 构建成功但找不到 MuseLoopChecks 二进制"
  keep_logs
  exit 1
fi
echo "跑全量检查：$CHECKS_BINARY（构建于 $(ls -l "$CHECKS_BINARY" | tr -s ' ' | cut -d' ' -f6,7)，上限 $FULL_CHECK_TIMEOUT s）"
CHECKS_LOG="$(mktemp -t museloop-checks)"
track_file "$CHECKS_LOG"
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
  keep_logs
  exit "$checks_rc"
fi

echo "== 收尾说明 =="
echo "- 桌面 App 已换成当前构建"
echo "- 终端输入 / 断线重连自检：连续 3 轮全绿（#53 已合并并关票）"
echo "- 人工真点 22 条：docs/measurements/50-new-user-smoke.md"
echo "- 截图对比 20 条：docs/reference/screenshot-comparison.md（都要有桌面会话的机器由人点）"
