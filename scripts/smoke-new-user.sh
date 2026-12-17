#!/usr/bin/env bash
# 全新用户冒烟（票 #50）。
#
# 用打包产物 MuseLoop.app + 一份隔离的 HOME 跑完整条真实链路：
# App 启动 → 依赖检测 → 起会话 → 派活 → 看 worker 实时画面 → 收回执。
#
# 隔离的 HOME 里没有：CAO 配置（CAO_HOME_DIR 是空的）、App 状态（app-state.json 不存在）、
# 历史会话（CAO 里一个 session 都没有）。终端落在自己的 hc session，不混进生产会话。
#
# 全程真实：真 cao-server、真 hc、真 codex、真模型。没有 mock，没有兜底。
#
# 用法：
#   scripts/smoke-new-user.sh [--keep] [--root DIR] [--app PATH] [--only-flow] [--skip-list]
#
# 参数：
#   --keep        跑完保留隔离目录（默认清掉）
#   --root DIR    隔离目录位置（默认 /tmp/museloop-smoke-50）
#   --app PATH    打包产物位置（默认 .build/package/MuseLoop.app）
#   --only-flow   只跑完整冒烟链路
#   --skip-list   跳过逐条功能那一段
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${APP_PATH:-$ROOT_DIR/.build/package/MuseLoop.app}"
# 隔离目录放在 /tmp（不是 $TMPDIR）：herdr-core 的 socket 路径有 103 字节上限，
# $TMPDIR 那种长路径会把它顶爆。
SMOKE_ROOT="${SMOKE_ROOT:-/tmp/museloop-smoke-50}"
# hc session 名也要短：socket 路径 = <state>/<session>/<session>.sock。
HC_SESSION_NAME="ms50"
KEEP=0
SKIP_LIST=0
ONLY_FLOW=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --keep) KEEP=1; shift ;;
    --root) SMOKE_ROOT="$2"; shift 2 ;;
    --app) APP="$2"; shift 2 ;;
    --only-flow) ONLY_FLOW=1; shift ;;
    --skip-list) SKIP_LIST=1; shift ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

BIN="$APP/Contents/MacOS/MuseLoop"
RESULTS="$SMOKE_ROOT/results"
LOGS="$SMOKE_ROOT/logs"
BASE=""

if [[ ! -x "$BIN" ]]; then
  echo "找不到打包产物：$BIN" >&2
  echo "先跑 scripts/package-app.sh 再跑本脚本。" >&2
  exit 2
fi

REAL_HOME="$HOME"
PORT="$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()')"
CAO_PID=""

log() { echo "[$(date +%H:%M:%S)] $*"; }

# 调 CAO 的 HTTP 接口（只用回环，不走代理）。
api() {
  local method="$1"; shift
  local path="$1"; shift
  curl -s --noproxy '*' --max-time 60 -X "$method" "$BASE$path" "$@"
}

cleanup() {
  local code=$?
  # 收掉自己建的夹具：运行、workflow、记忆、session。
  if [[ -n "$BASE" ]]; then
    local run_id
    run_id="$(api GET '/workflows/runs' 2>/dev/null | python3 -c '
import json,sys
try:
    runs = json.load(sys.stdin).get("runs") or []
except Exception:
    runs = []
print(next((r.get("run_id") or r.get("id") or "") for r in runs if "ms50" in str(r.get("workflow_name") or r.get("name") or "")), "")
' 2>/dev/null)"
    [[ -n "$run_id" ]] && api DELETE "/workflows/runs/$run_id" >/dev/null 2>&1
    api DELETE "/workflows/ms50-smoke-wf" >/dev/null 2>&1
    api DELETE "/workflows/ms50-smoke-wf-steps" >/dev/null 2>&1
    api DELETE "/memory/ms50-smoke-memory" >/dev/null 2>&1
    api DELETE "/sessions/ms50-fixture" >/dev/null 2>&1
  fi
  if [[ -n "$CAO_PID" ]] && kill -0 "$CAO_PID" 2>/dev/null; then
    kill "$CAO_PID" 2>/dev/null
    wait "$CAO_PID" 2>/dev/null
  fi
  # 停掉这次冒烟自己起的 herdr-core（隔离 HOME 里的那一份）
  env HOME="$SMOKE_ROOT/home" HC_SESSION="$HC_SESSION_NAME" hc server stop >/dev/null 2>&1
  if [[ "$KEEP" == "1" ]]; then
    log "保留隔离目录：$SMOKE_ROOT"
  else
    find "$SMOKE_ROOT" -mindepth 1 -delete 2>/dev/null
    rmdir "$SMOKE_ROOT" 2>/dev/null
    log "已清理隔离目录：$SMOKE_ROOT"
  fi
  exit $code
}
trap cleanup EXIT

log "清空隔离目录并重建"
find "$SMOKE_ROOT" -mindepth 1 -delete 2>/dev/null
mkdir -p "$SMOKE_ROOT/home" "$RESULTS" "$LOGS"
# 整段脚本就在隔离目录里跑：cao-server 的工作目录就是 session 的工作目录，
# agent 写的任务说明文件之类的产物落在隔离目录，不往用户的仓库里扔东西。
cd "$SMOKE_ROOT" || exit 1

# 隔离环境变量：
# - HOME 指到空目录：CAO 配置、App 状态、日志、herdr-core 状态全在里面，等于全新用户；
# - CAO_HOME_DIR：CAO 的数据目录，也是空的；
# - MUSELOOP_CAO_PORT：CAO 跑在别的端口上，不碰生产的 9889；
# - HC_SESSION：终端落在自己的 hc session，不混进生产的 cao 会话；
# - CODEX_HOME / ~/.codex：用户自己的 codex 登录状态（全新用户这里会是未登录，见依赖检测那一步）。
export HOME="$SMOKE_ROOT/home"
export CAO_HOME_DIR="$HOME/.aws/cli-agent-orchestrator"
export MUSELOOP_CAO_PORT="$PORT"
export MUSELOOP_APP_STATE_FILE="$HOME/Library/Application Support/MuseLoop/app-state.json"
export MUSELOOP_APP_STATE_SUITE="museloop.smoke50"
export HC_SESSION="$HC_SESSION_NAME"
export PATH="$REAL_HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export CODEX_HOME="$REAL_HOME/.codex"
export MUSELOOP_CAO_SERVER_PATH="$APP/Contents/Resources/bin/cao-server"
export MUSELOOP_HC_PATH="$(command -v hc)"
export MUSELOOP_CAO_BASE_URL="http://127.0.0.1:$PORT"
# 插件面默认是关的（CAO_AGENT_PLUGINS_ENABLED 默认 off），关着时插件页只有一条 404。
# 这次冒烟把它打开，插件页才有东西可验。
export CAO_AGENT_PLUGINS_ENABLED=1
BASE="http://127.0.0.1:$PORT"

mkdir -p "$CAO_HOME_DIR"
# 用户的 codex 登录状态照旧：把真实的 codex home 链进隔离 HOME。
# 这是链接不是拷贝，凭据不落在临时目录里；codex 照常把会话写回它自己的目录。
ln -sfn "$REAL_HOME/.codex" "$SMOKE_ROOT/home/.codex"
# 模板目录同理：App 按 NSHomeDirectory 写模板，hc 按 core 的 HOME 读模板，
# 两边得看同一个目录，否则模板清单永远是空的。
mkdir -p "$SMOKE_ROOT/home/.config"
ln -sfn "$REAL_HOME/.config/herdr-core" "$SMOKE_ROOT/home/.config/herdr-core"
cat > "$CAO_HOME_DIR/settings.json" <<'JSON'
{
  "logging": { "level": "INFO" },
  "terminal": { "backend": "herdr-app", "herdr_app_session": "ms50" }
}
JSON

# ---- 起隔离的 herdr-core（终端落在自己的 hc session）----
log "起隔离的 herdr-core（终端落在自己的 hc session：${HC_SESSION_NAME}）"
# 终端继承 core 的环境，所以 core 要带着 codex 的登录状态起来，
# 否则 codex 会停在首次登录向导那里。
hc ls --json >/dev/null 2>&1

# ---- 起隔离的 cao-server（用打包产物自带的那个二进制）----
log "起 cao-server（打包产物自带）：端口 $PORT"
"$APP/Contents/Resources/bin/cao-server" --port "$PORT" > "$LOGS/cao-server.log" 2>&1 &
CAO_PID=$!

health=""
for _ in $(seq 1 60); do
  health="$(curl -s --noproxy '*' --max-time 3 "$BASE/health" 2>/dev/null)"
  if [[ -n "$health" ]]; then break; fi
  sleep 1
done
if [[ -z "$health" ]]; then
  echo "cao-server 没起来，日志：$LOGS/cao-server.log" >&2
  tail -20 "$LOGS/cao-server.log" >&2
  exit 1
fi
log "cao-server 健康：$health"

# ---- 跑一条自检开关，把真实输出存下来 ----
FAILED=0
SKIPPED=0

# 判断这次失败是不是「前置缺失」，不是产品缺陷。
# 前置缺失的项显式 SKIP 并写清原因（和票 #3、#8 的做法一致）。
precondition_reason() {
  local name="$1"
  local out="$2"
  case "$name" in
    fleet-check)
      if grep -q 'No fleet configured' "$out" 2>/dev/null; then
        echo "本机没部署 fleet：CAO_ELASTIC_BROKER_URL/CAO_ELASTIC_BROKER_TOKEN 未配，接口返回 503"
        return 0
      fi
      ;;
    codex-status|app-self-check)
      if grep -q '"loginState" : "notLoggedIn"' "$out" 2>/dev/null; then
        echo "全新用户没有 codex 登录状态：要先在终端里 codex login"
        return 0
      fi
      ;;
    machine-list-ui-check|machine-list-check)
      if grep -q 'No machines configured' "$out" 2>/dev/null; then
        echo "本机没有可用的 machine（全新用户环境）"
        return 0
      fi
      ;;
    window-check)
      # 退出码 2：没拿到主窗口，标题这轮无从断言（不是标题缺陷）。
      if grep -q '"skipped"[[:space:]]*:[[:space:]]*true' "$out" 2>/dev/null; then
        echo "本机已有同一个 bundle id 的 App 实例在跑，macOS 不再给新实例开窗，主窗口标题这轮没验成"
        return 0
      fi
      ;;
  esac
  return 1
}

run_check() {
  local name="$1"; shift
  local out="$RESULTS/$name.log"
  "$BIN" "$@" > "$out" 2>&1
  local code=$?
  if [[ $code -ne 0 ]]; then
    local reason=""
    reason="$(precondition_reason "$name" "$out")"
    if [[ -n "$reason" ]]; then
      echo "SKIP  ${name}：${reason}"
      SKIPPED=$((SKIPPED + 1))
      return 0
    fi
  fi
  if [[ $code -eq 0 ]]; then
    echo "PASS  ${name}（退出码 0）"
  else
    echo "FAIL  ${name}（退出码 ${code}）"
    FAILED=$((FAILED + 1))
  fi
  return 0
}

if [[ "$ONLY_FLOW" != "1" ]]; then
  log "第 1 步：App 启动与依赖检测"
  run_check app-self-check --self-check
  run_check codex-status --codex-status
  run_check daemon-probe --daemon-probe
  run_check window-check --window-check
  run_check daemon-check --daemon-check
fi

log "第 2 步：完整冒烟链路（依赖检测 → 起会话 → 派活 → 看 worker 画面 → 收回执）"
run_check smoke-flow --smoke-flow-check

if [[ "$SKIP_LIST" != "1" && "$ONLY_FLOW" != "1" ]]; then
  log "铺最小夹具：一个常驻 session、一条记忆、一个 workflow 运行"
  # 常驻 session：session 列表、终端画面这些检查要有东西可读。
  api POST "/sessions?agent_profile=developer&provider=codex&session_name=ms50-fixture" >/dev/null
  # 一条记忆：记忆面板与关系图要有东西可读。
  api POST "/internal/memory/store" -H 'Content-Type: application/json' \
    -d '{"content":"票 #50 冒烟夹具记忆：全新用户第一次打开 MuseLoop 走的那条路。","scope":"global","memory_type":"project","key":"ms50-smoke-memory","tags":"smoke"}' >/dev/null
  # 一个 workflow 运行：运行详情要有东西可读。
  # 两份夹具：
  # - 脚本式（没有 step）：跑两次，运行对比要有得比；
  # - 声明式（有 step）：运行才有事件，事件时间线要读。
  WF_SOURCE='from cao_workflow import emit_output


def main() -> None:
    emit_output({"ticket": 50})


if __name__ == "__main__":
    main()'
  api POST "/workflows" -H 'Content-Type: application/json' \
    -d "$(python3 -c 'import json,sys;print(json.dumps({"name":"ms50-smoke-wf","source":sys.stdin.read(),"tier":"python"}))' <<< "$WF_SOURCE")" >/dev/null
  WF_STEPS='name: ms50-smoke-wf-steps
description: 票 #50 冒烟夹具
mode: sequential
steps:
  - id: reply
    provider: codex
    agent: reviewer
    prompt: "Reply with exactly: PASS"'
  api POST "/workflows" -H 'Content-Type: application/json' \
    -d "$(python3 -c 'import json,sys;print(json.dumps({"name":"ms50-smoke-wf-steps","source":sys.stdin.read(),"tier":"yaml"}))' <<< "$WF_STEPS")" >/dev/null
  # 第一次提交会被审批门拦住（这是 CAO 的设计），把计划批了再提交一次。
  PLAN_ID="$(api POST "/workflows/runs:submit" -H 'Content-Type: application/json' \
    -d '{"name_or_path":"ms50-smoke-wf","inputs":{}}' | python3 -c '
import json,sys
try:
    d = json.load(sys.stdin)
except Exception:
    d = {}
print((d.get("detail") or {}).get("plan_id", ""))
')"
  if [[ -n "$PLAN_ID" ]]; then
    api POST "/workflows/plans/approve" -H 'Content-Type: application/json' \
      -d "{\"plan_id\":\"$PLAN_ID\"}" >/dev/null
    api POST "/workflows/runs:submit" -H 'Content-Type: application/json' \
      -d '{"name_or_path":"ms50-smoke-wf","inputs":{}}' >/dev/null
    # 再跑一次：运行对比要两次运行才有得比。
    api POST "/workflows/runs:submit" -H 'Content-Type: application/json' \
      -d '{"name_or_path":"ms50-smoke-wf","inputs":{}}' >/dev/null
  fi
  # 带 step 的那份也跑起来：事件时间线要有事件。
  # 提交后要确认「最近一次运行」就是这份带 step 的，否则事件时间线读到的是脚本式运行，
  # 没有 step 就没有事件。提交被审批门拦下时批了再交，交不上就重试。
  for _ in 1 2 3; do
    STEPS_PLAN_ID="$(api POST "/workflows/runs:submit" -H 'Content-Type: application/json' \
      -d '{"name_or_path":"ms50-smoke-wf-steps","inputs":{}}' | python3 -c '
import json,sys
try:
    d = json.load(sys.stdin)
except Exception:
    d = {}
print((d.get("detail") or {}).get("plan_id", ""))
')"
    if [[ -n "$STEPS_PLAN_ID" ]]; then
      api POST "/workflows/plans/approve" -H 'Content-Type: application/json' \
        -d "{\"plan_id\":\"$STEPS_PLAN_ID\"}" >/dev/null
      api POST "/workflows/runs:submit" -H 'Content-Type: application/json' \
        -d '{"name_or_path":"ms50-smoke-wf-steps","inputs":{}}' >/dev/null
    fi
    sleep 3
    NEWEST="$(api GET "/workflows/runs" | python3 -c '
import json,sys
try:
    runs = json.load(sys.stdin).get("runs") or []
except Exception:
    runs = []
print((runs[0] or {}).get("workflow_name", "") if runs else "")
')"
    if [[ "$NEWEST" == "ms50-smoke-wf-steps" ]]; then break; fi
  done

  log "第 3 步：逐条功能"
  while IFS= read -r switch; do
    [[ -z "$switch" ]] && continue
    name="${switch#--}"
    run_check "$name" "$switch"
  done <<'SWITCHES'
--session-list-check
--session-list-ui-check
--terminal-map-check
--templates-keep-check
--system-page-check
--settings-check
--system-settings-check
--system-ops-check
--machine-list-check
--machine-list-ui-check
--toolbox-check
--profile-check
--profile-edit-check
--terminal-check
--terminal-input-check
--terminal-reconnect-check
--split-workspace-check
--output-viewer-check
--cao-tui-check
--new-session-check
--new-session-ui-check
--task-delivery-check
--fleet-check
--fleet-ui-check
--fleet-ui-check-all
--inbox-check
--prompt-presets-check
--workflow-list-check
--plugin-list-check
--plugin-list-ui-check
--workflow-list-ui-check
--workflow-editor-check
--plan-approval-ui-check
--notification-check
--memory-check
--memory-ui-check
--run-detail-check
--compare-diagnostics-check
--step-terminal-check
--event-timeline-check
--replay-check
--flow-list-check
--flow-list-ui-check
--memory-graph-check
--memory-graph-ui-check
--memory-graph-render-check
SWITCHES
fi

log "逐条功能：失败 $FAILED 条"
log "前置缺失显式跳过：$SKIPPED 条"
log "真实输出目录：$RESULTS"
exit $FAILED
