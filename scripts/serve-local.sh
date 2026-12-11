#!/usr/bin/env bash
# 本机启动 museloop Web 服务（不用 Docker）
#
# 四步：uv sync → 初始化状态库（幂等）→ 启动服务 → 等 /health 返回 200。
# 服务日志写在状态根目录的 logs/serve.log，进程号写在状态根目录的 serve.pid。

set -euo pipefail

HOST="127.0.0.1"
PORT="8000"
TERMINAL="auto"
FOREGROUND=0

usage() {
  cat <<'EOF'
本机启动 museloop Web 服务（不用 Docker）

用法：scripts/serve-local.sh [选项]

选项：
  --host <地址>       监听地址，默认 127.0.0.1
  --port <端口>       监听端口，默认 8000
  --terminal <后端>   终端后端：auto|herdr-app|herdr|tmux，默认 auto
                      auto = 有 hc（herdr-core）就用 herdr-app，否则退回 tmux
  --foreground        前台运行（Ctrl-C 停），默认后台运行
  -h, --help          显示本帮助

环境变量：
  MUSELOOP_HOME_DIR   状态根目录。代码真正认的是 CAO_HOME_DIR，本脚本把
                      MUSELOOP_HOME_DIR 当成它的别名，两个都设时以 CAO_HOME_DIR 为准
  CAO_HOME_DIR        同上，默认 ~/.aws/cli-agent-orchestrator
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --host) HOST="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --terminal) TERMINAL="$2"; shift 2 ;;
    --foreground|-f) FOREGROUND=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "不认识的参数：$1" >&2; usage >&2; exit 2 ;;
  esac
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# 状态根目录。constants.py 只读 CAO_HOME_DIR（导入时求值），默认在
# ~/.aws/cli-agent-orchestrator。规格书写的 MUSELOOP_HOME_DIR 代码里没有，
# 这里仅作别名，方便照规格书调用。
STATE_DIR="${CAO_HOME_DIR:-${MUSELOOP_HOME_DIR:-$HOME/.aws/cli-agent-orchestrator}}"
export CAO_HOME_DIR="$STATE_DIR"
LOG_DIR="$STATE_DIR/logs"
LOG_FILE="$LOG_DIR/serve.log"
PID_FILE="$STATE_DIR/serve.pid"

echo "==> 同步依赖"
uv sync

# 解释器取 venv 里的 python 绝对路径：后台启动时记下的进程号就是这个
# python 本身，kill 才能真的把服务停掉（包一层 uv run 就 kill 不掉了）。
PYTHON_BIN="$(uv run python -c 'import sys; print(sys.executable)')"

# 命令解析：包名重命名（src/museloop）落地后走 museloop-* 入口脚本，
# 还没落地就退回源码目录直接跑模块。
if "$PYTHON_BIN" -c "import museloop" >/dev/null 2>&1; then
  INIT_CMD=("$PYTHON_BIN" -m museloop.cli.main init)
  SERVE_CMD=("$PYTHON_BIN" -m museloop.api.main)
elif [ -d "$REPO_ROOT/src/cli_agent_orchestrator" ]; then
  export PYTHONPATH="$REPO_ROOT/src${PYTHONPATH:+:$PYTHONPATH}"
  INIT_CMD=("$PYTHON_BIN" -m cli_agent_orchestrator.cli.main init)
  SERVE_CMD=("$PYTHON_BIN" -m cli_agent_orchestrator.api.main)
else
  echo "找不到 museloop 包：src/museloop 与 src/cli_agent_orchestrator 都不存在" >&2
  exit 1
fi

# 终端后端：museloop 只用 herdr-core（hc），没装 hc 才退回代码自带的 tmux 默认值。
case "$TERMINAL" in
  auto)
    if command -v hc >/dev/null 2>&1; then
      TERMINAL="herdr-app"
    else
      TERMINAL="tmux"
      echo "警告：没找到 hc（herdr-core），退回 tmux 后端。museloop 只支持 herdr-core。" >&2
    fi
    ;;
esac

echo "==> 初始化状态库（幂等）"
"${INIT_CMD[@]}"

mkdir -p "$LOG_DIR"

if [ "$FOREGROUND" = "1" ]; then
  echo "==> 前台启动：${SERVE_CMD[*]} --host $HOST --port $PORT --terminal $TERMINAL"
  exec "${SERVE_CMD[@]}" --host "$HOST" --port "$PORT" --terminal "$TERMINAL"
fi

# 端口已经被别人占着时直接说清楚：否则服务起不来，日志里只有一句
# "address already in use"，而健康检查会打到别人的服务上，误报启动成功。
if curl -s -o /dev/null --noproxy '*' --max-time 2 "http://$HOST:$PORT/health"; then
  echo "$HOST:$PORT 上已经有服务在跑，先停掉它，或者换个 --port" >&2
  exit 1
fi

echo "==> 后台启动：--host $HOST --port $PORT --terminal $TERMINAL"
# os.setsid 另起一个会话：启动方退出会话后服务还活着，不会被一起收走。
# macOS 没有 setsid 命令，用 python 的 os.setsid 顶替；已经是会话组长时
# 会抛 EPERM，这时忽略即可，nohup 还在。
nohup "$PYTHON_BIN" -c 'import os,sys
try: os.setsid()
except OSError: pass
os.execv(sys.argv[1], sys.argv[1:])' \
  "${SERVE_CMD[@]}" --host "$HOST" --port "$PORT" --terminal "$TERMINAL" >>"$LOG_FILE" 2>&1 &
SERVER_PID=$!
echo "$SERVER_PID" > "$PID_FILE"

# 等 /health 返回 200 再报地址。进程先死掉就立刻报错，
# 否则会把别的服务占着同一个端口误判成启动成功。
echo "==> 等待 http://$HOST:$PORT/health"
READY=0
for _ in $(seq 1 60); do
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    echo "服务进程已退出，最后 20 行日志：" >&2
    tail -20 "$LOG_FILE" >&2 || true
    exit 1
  fi
  CODE="$(curl -s -o /dev/null -w '%{http_code}' --noproxy '*' "http://$HOST:$PORT/health" || true)"
  if [ "$CODE" = "200" ]; then READY=1; break; fi
  sleep 1
done

if [ "$READY" != "1" ]; then
  echo "60 秒内 /health 没返回 200，最后 20 行日志：" >&2
  tail -20 "$LOG_FILE" >&2 || true
  exit 1
fi

cat <<EOF

museloop 已启动
  访问地址：http://${HOST}:${PORT}
  健康检查：http://${HOST}:${PORT}/health
  接口清单：http://${HOST}:${PORT}/openapi.json
  进程号：  ${SERVER_PID}（记录在 ${PID_FILE}）
  日志：    ${LOG_FILE}
  状态目录：${STATE_DIR}

停止：kill \$(cat "${PID_FILE}")
EOF
