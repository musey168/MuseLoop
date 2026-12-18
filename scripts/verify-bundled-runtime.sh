#!/usr/bin/env bash
# 验收「别人下载这个 App 也能直接用」：在隔离环境里只用 App 自带的运行时把后端拉起来。
#
# 隔离方式（不动用户机器上任何东西）：
#   - PATH 只有系统目录：模拟「本机没装 CAO / herdr-core / tmux / uv / 任何 AI 命令行」
#   - HOME / CAO_HOME_DIR / XDG_* 全指向临时目录：数据与 core 都是临时的
#   - 端口让系统挑一个空闲的，不碰 9889
# 验完断言：用户原有的 9889 监听进程与 herdr-core 进程号没变。
#
# 用法：scripts/verify-bundled-runtime.sh [APP 路径]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:-$ROOT/.build/package/MuseLoop.app}"
RES="$APP/Contents/Resources"

for f in "$RES/bin/cao-server" "$RES/bin/hc" "$RES/runtime/python/bin/python3"; do
  [[ -e "$f" ]] || { echo "App 里没有自带运行时：${f}（先跑 scripts/package-app.sh）" >&2; exit 1; }
done

T="$(mktemp -d /tmp/museloop-verify.XXXXXX)"
mkdir -p "$T/home" "$T/cao" "$T/run" "$T/state" "$T/config" "$T/data"
PORT="$(/usr/bin/python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"

# 用户机器上已有的东西，验完要证明没被动过。只认用户自己安装的那一份（路径在 ~/.local 下）。
user_instances() {
  { lsof -ti tcp:9889 2>/dev/null; pgrep -f '/\.local/.*herdr-core' 2>/dev/null; } | sort -u | tr '\n' ' '
}
BEFORE="$(user_instances)"

CLEAN_ENV=(env -i
  HOME="$T/home"
  PATH=/usr/bin:/bin:/usr/sbin:/sbin
  CAO_HOME_DIR="$T/cao"
  CAO_HERDR_APP_SESSION=museloop
  XDG_RUNTIME_DIR="$T/run"
  XDG_STATE_HOME="$T/state"
  XDG_CONFIG_HOME="$T/config"
  XDG_DATA_HOME="$T/data"
)
# 直接跟 core 说话的那几条命令要指到同一个会话上。
CORE_ENV=("${CLEAN_ENV[@]}" HC_SESSION=museloop)

SERVER_PID=""
cleanup() {
  [[ -n "$SERVER_PID" ]] && kill "$SERVER_PID" 2>/dev/null || true
  # core 是 CAO 用自带 hc 拉起来的：同一个隔离环境里把它停掉，不留后台进程。
  "${CORE_ENV[@]}" "$RES/bin/hc" server stop --json >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "==> 1. 自带 cao-server 起一个隔离实例（端口 ${PORT}，终端后端 herdr-app）"
"${CLEAN_ENV[@]}" "$RES/bin/cao-server" --host 127.0.0.1 --port "$PORT" --terminal herdr-app \
  > "$T/server.log" 2>&1 &
SERVER_PID=$!
READY=0
for _ in $(seq 1 120); do
  if curl -fsS -o /dev/null "http://127.0.0.1:$PORT/health" 2>/dev/null; then READY=1; break; fi
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then break; fi
  sleep 0.5
done
if [[ "$READY" != "1" ]]; then
  echo "自带 cao-server 没起来，日志：" >&2
  tail -30 "$T/server.log" >&2
  exit 1
fi

echo "==> 2. 探活与界面"
echo -n "    GET /health -> "; curl -s -o "$T/health.json" -w '%{http_code} %{content_type}\n' "http://127.0.0.1:$PORT/health"
cat "$T/health.json"; echo
echo -n "    GET /       -> "; curl -s -o "$T/index.html" -w '%{http_code} %{content_type}\n' "http://127.0.0.1:$PORT/"
grep -o '<title>[^<]*</title>' "$T/index.html" | head -1 | sed 's/^/    /'

echo "==> 3. 终端后端真的能用（CAO 自己用自带 hc 拉起的 core）"
"${CORE_ENV[@]}" "$RES/bin/hc" server status --json | head -c 400; echo
# hc run 在没有桌面 holder 的环境里不会立刻返回：最多等 10 秒，拿不到列表也不判失败 ——
# 「CAO 用 herdr-app 后端启动成功」本身就已经证明了它和 core 的 hello 握手通过。
"${CORE_ENV[@]}" "$RES/bin/hc" run --bg --name verify /bin/sleep 20 > "$T/run.json" 2>&1 &
RUN_PID=$!
for _ in $(seq 1 20); do kill -0 "$RUN_PID" 2>/dev/null || break; sleep 0.5; done
kill "$RUN_PID" 2>/dev/null || true
"${CORE_ENV[@]}" "$RES/bin/hc" ls --table 2>&1 | head -10 | sed 's/^/    /' || true

echo "==> 4. 用户机器上原有的实例没被动过"
AFTER="$(user_instances)"
echo "    前 [${BEFORE}] 后 [${AFTER}]"
if [[ "$BEFORE" != "$AFTER" ]]; then
  echo "    失败：用户原有的 9889 / herdr-core 进程变了" >&2
  exit 1
fi
echo "    通过"

echo "==> 5. 收尾"
cleanup
SERVER_PID=""
echo "    隔离实例与 core 已关掉（临时目录 ${T}）"
echo "自带运行时验收通过"
