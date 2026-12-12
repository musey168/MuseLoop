#!/usr/bin/env bash
# 阶段一验收总入口（票 #93）：一条命令跑完 #62–#92、#175/#176/#178 的验收。
# 用法：
#   scripts/acceptance.sh                 # 全跑：静态检查 + 单元/契约 + 反例 + 真实 e2e + GitLab 策略
#   scripts/acceptance.sh --fast          # 跳过 ~10 分钟的真实 e2e（迭代用）
#   REQUIRE_GITLAB=1 scripts/acceptance.sh  # 缺 GitLab 凭据时失败（最终签收用）
# 真实写回：设 GITLAB_URL、GITLAB_TOKEN、GITLAB_PROJECT、MUSELOOP_LIVE_GITLAB_ISSUE
# （或 MUSELOOP_LIVE_GITLAB=1 触发）。GitLab 读契约始终执行；live 真实读另用
# MUSELOOP_LIVE_GITLAB_READ_TOKEN（可选 BASE/PROJECT）强断言真实 issue+评论，缺令牌则 PENDING。
# 说明与逐票对照见 docs/验收对照表.md。
set -uo pipefail

cd "$(dirname "$0")/.."

FAST=0
for arg in "$@"; do
  case "$arg" in
    --fast) FAST=1 ;;
    -h | --help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "未知参数：$arg（可用 --fast / --help）" >&2; exit 2 ;;
  esac
done

if [ -t 1 ]; then B=$'\033[1m'; G=$'\033[32m'; R=$'\033[31m'; Y=$'\033[33m'; N=$'\033[0m'; else B=''; G=''; R=''; Y=''; N=''; fi

results=()
pended=()
fail=0

phase() { printf '\n%s== %s ==%s\n' "$B" "$1" "$N"; }
ok() { printf '%s  ✔ %s%s\n' "$G" "$1" "$N"; results+=("PASS  $1"); }
bad() { printf '%s  ✘ %s%s\n' "$R" "$1" "$N"; results+=("FAIL  $1"); fail=1; }
pend() { printf '%s  ⏸ %s%s\n' "$Y" "$1" "$N"; pended+=("$1"); }

# run_quiet 跑一条命令，成功只报一行，失败回显尾部；<label> <cmd...>
run_quiet() {
  local label="$1"
  shift
  local out
  if out=$("$@" 2>&1); then
    ok "$label"
    [ -n "$out" ] && printf '%s\n' "$out" | tail -1
  else
    bad "$label"
    printf '%s\n' "$out" | tail -40
  fi
}

# ---------- 预检 ----------
phase "0/5 预检"
printf 'go:      %s\n' "$(go version)"
printf 'codex:   %s\n' "$(command -v codex || echo '未找到（真实 e2e 会 skip）')"
MM_ENV="${MUSELOOP_MINIMAX_ENV:-/Users/csb/code.noindex/museloop/.secrets/minimax.env}"
if [ -f "$MM_ENV" ] && grep -q '^MINIMAX_API_KEY=' "$MM_ENV" 2>/dev/null; then
  ok "MiniMax 凭据存在（${MM_ENV}）"
else
  printf '%s  注意：未找到 MiniMax 凭据 %s，真实 e2e 会 skip%s\n' "$Y" "${MM_ENV}" "$N"
fi

# ---------- 1 静态检查 ----------
phase "1/5 静态检查（build / vet / gofmt）"
run_quiet "go build ./..." go build ./...
run_quiet "go vet ./..." go vet ./...
fmt_out=$(gofmt -l . 2>&1)
if [ -z "$fmt_out" ]; then ok "gofmt -l .（无未格式化文件）"; else bad "gofmt -l . 存在未格式化文件"; printf '%s\n' "$fmt_out"; fi

# ---------- 2 单元与契约用例 ----------
phase "2/5 单元与契约用例（go test ./...，覆盖状态机、契约、校验与错误路径）"
run_quiet "go test ./..." go test ./...

# ---------- 3 故意失败反例 ----------
phase "3/5 故意失败反例（断言引擎给出正确状态与原因）"
printf '  ①门禁红 → failed（原因含「门禁失败」）  ②交接缺失 → failed（原因含「反馈接不上」）\n'
run_quiet "反例①门禁红 + ②交接缺失" go test ./internal/scheduler/ -run 'TestGateOverLimitFails|TestRunOneHandoffMissing|TestRunOneHandoffIncomplete' -v
if [ "$FAST" -eq 1 ]; then
  pend "反例③上下文丢失（真实 e2e，--fast 跳过；逻辑由单元 TestResumeRejectsLostContext 兜住）"
else
  printf '  ③上下文丢失 → 会话 lost + 运行历史含「上下文丢失」（真 codex，无 rollout 线程）\n'
  run_quiet "反例③上下文丢失" go test -tags e2e ./internal/harness/codex/ -run 'TestResumeContextLostE2E' -v -timeout 10m
fi

# ---------- 4 真实闭环 e2e ----------
if [ "$FAST" -eq 1 ]; then
  phase "4/5 真实闭环 e2e（--fast 跳过）"
  pend "真实 e2e：app-server(#73) / 私有 home(#74) / 建票→agent 干活→提交→待确认(#76)"
else
  phase "4/5 真实闭环 e2e（真 codex + 真 MiniMax，约 8–12 分钟）"
  printf '  #73 app-server 常驻与重启、#74 私有 CODEX_HOME、#76 建票→agent 干活→提交→waiting_human（off-TMPDIR 生产路径）\n'
  run_quiet "#73 app-server 常驻/重启" go test -tags e2e ./internal/harness/codex/ -run TestAppServerE2E -v -timeout 10m
  run_quiet "#74 私有 CODEX_HOME" go test -tags e2e ./internal/workspace/ -run TestCodexHomeE2E -v -timeout 10m
  run_quiet "#76 建票→agent 干活→提交→待确认（off-TMPDIR）" go test -tags e2e ./internal/scheduler/ -run '^TestSandboxGitCommitOutsideTmpdir$' -v -timeout 20m
fi

# ---------- 5 GitLab（#82/#83）策略 ----------
phase "5/5 GitLab 适配器 #82/#83"
gl_url="${GITLAB_URL:-}"
gl_tok="${GITLAB_TOKEN:-}"
gl_project="${GITLAB_PROJECT:-}"
gl_issue="${MUSELOOP_LIVE_GITLAB_ISSUE:-}"
require_gl="${REQUIRE_GITLAB:-0}"
# #82 读用独立令牌/站点：避免把公司写回 token 误发给公网 gitlab.com；不设则匿名读。
read_tok="${MUSELOOP_LIVE_GITLAB_READ_TOKEN:-}"
read_base="${MUSELOOP_LIVE_GITLAB_READ_BASE:-}"
read_project="${MUSELOOP_LIVE_GITLAB_READ_PROJECT:-}"
has_creds=0
if [ -n "$gl_url" ] && [ -n "$gl_tok" ]; then has_creds=1; fi

# #82 读一：契约用例（确定性，真 HTTP 契约 + 真路径），不含 live，单独一档计 PASS/FAIL。
run_quiet "GitLab 契约用例 #82（不含 live）" \
  go test ./internal/tracker/gitlab/ -skip '^(TestFetchLiveRead|TestWriteBackLive)$' -v

# #82 读二：live 真实读。只有真跑到并强断言「真实 issue + 真实评论」才算 PASS；
# 匿名降级（无令牌）或网络不可用一律 PENDING，不冒充「已验证评论」，也不整包计 PASS。
live_read_out=$(env \
  MUSELOOP_LIVE_GITLAB_READ_TOKEN="$read_tok" \
  MUSELOOP_LIVE_GITLAB_READ_BASE="$read_base" \
  MUSELOOP_LIVE_GITLAB_READ_PROJECT="$read_project" \
  go test ./internal/tracker/gitlab/ -run '^TestFetchLiveRead$' -v 2>&1)
live_read_rc=$?
if [ "$live_read_rc" -ne 0 ]; then
  bad "#82 live 真实读失败（真实 issue/评论断言未过）"
  printf '%s\n' "$live_read_out" | tail -40
elif printf '%s' "$live_read_out" | grep -q 'LIVE_READ_COMMENTS=verified'; then
  ok "#82 live 真实读：真实 issue + 真实评论已验"
elif printf '%s' "$live_read_out" | grep -q 'LIVE_READ_COMMENTS=unavailable'; then
  pend "#82 live 真实读：真实 issue 已验、真实评论未验证（缺 MUSELOOP_LIVE_GITLAB_READ_TOKEN，不冒充已验证）"
elif printf '%s' "$live_read_out" | grep -q -- '--- SKIP'; then
  pend "#82 live 真实读：未跑（网络不可用/超时，非产品失败）"
else
  bad "#82 live 真实读：结果不可判定"
  printf '%s\n' "$live_read_out" | tail -40
fi

# #83 写：只有真实写回是 opt-in。缺凭据/缺测试 issue 时只把这一项标 PENDING，不再拖累 #82。
want_live=0
if [ "$has_creds" = "1" ] || [ "${MUSELOOP_LIVE_GITLAB:-0}" = "1" ]; then want_live=1; fi
if [ "$want_live" = "1" ]; then
  missing=""
  [ -z "$gl_url" ] && missing="${missing}GITLAB_URL "
  [ -z "$gl_tok" ] && missing="${missing}GITLAB_TOKEN "
  [ -z "$gl_project" ] && missing="${missing}GITLAB_PROJECT "
  [ -z "$gl_issue" ] && missing="${missing}MUSELOOP_LIVE_GITLAB_ISSUE "
  if [ -n "$missing" ]; then
    if [ "$require_gl" = "1" ]; then
      bad "#83 真实写回缺少 ${missing% }（REQUIRE_GITLAB=1 要求必须执行）"
    else
      pend "#83 真实写回：PENDING（缺少 ${missing% }）"
    fi
  else
    run_quiet "GitLab 真实写回 #83（issue #$gl_issue）" \
      env MUSELOOP_LIVE_GITLAB=1 \
      GITLAB_URL="$gl_url" GITLAB_TOKEN="$gl_tok" GITLAB_PROJECT="$gl_project" \
      MUSELOOP_LIVE_GITLAB_ISSUE="$gl_issue" \
      go test ./internal/tracker/gitlab/ -run '^TestWriteBackLive$' -v
  fi
else
  if [ "$require_gl" = "1" ]; then
    bad "#83 真实写回 PENDING (GitLab 凭据未提供)，但 REQUIRE_GITLAB=1 要求必须执行"
  else
    pend "#83 真实写回：PENDING（缺 GITLAB_URL / GITLAB_TOKEN）"
  fi
fi

# ---------- 汇总 ----------
phase "汇总"
for r in "${results[@]}"; do printf '  %s\n' "$r"; done
if [ "${#pended[@]}" -gt 0 ]; then
  printf '\n%sPENDING（未完全签收）：%s\n' "$Y" "$N"
  for p in "${pended[@]}"; do printf '  ⏸ %s\n' "$p"; done
fi
if [ "$fail" -ne 0 ]; then
  printf '\n%s验收结果：失败%s\n' "$R" "$N"
  exit 1
fi
if [ "${#pended[@]}" -gt 0 ]; then
  printf '\n%s验收结果：已跑部分全部通过，但存在 PENDING，未完全签收%s\n' "$Y" "$N"
  exit 0
fi
printf '\n%s验收结果：全部通过%s\n' "$G" "$N"
