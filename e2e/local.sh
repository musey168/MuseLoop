#!/usr/bin/env bash
# Runs the live e2e suite against a throwaway MuseLoop built from THIS
# checkout, so unmerged changes can be exercised end to end.
#
#   ./local.sh                     API scenarios (default)
#   ./local.sh api/30-runs.test.mjs api/35-runner-mode.test.mjs
#   ./local.sh all                 API, then UI
#
# It starts its own platform process on a throwaway SQLite file, seeds a user
# with an API token and a local bare Git repository for the repository-bound
# scenarios, and removes all of it afterwards.
#
# Optional environment:
#   MUSELOOP_E2E_EXECUTOR           CLI executor ID (default codebuddy)
#   MUSELOOP_E2E_CLI_KEY            enables real-model scenarios for that CLI
#   MUSELOOP_E2E_CLI_BASE_URL       optional custom model gateway
#   MUSELOOP_E2E_CODEBUDDY_API_KEY  legacy CodeBuddy credential input
#   MUSELOOP_E2E_CODEBUDDY_INTERNET CodeBuddy network environment (default
#                                    empty: the international site)
#   MUSELOOP_E2E_LOCAL_PORT         platform port (default 18090)
#   MUSELOOP_E2E_MODEL_SANDBOX      sandbox for model scenarios (default
#                                    e2e-native, which uses the host's CLIs)
#   MUSELOOP_E2E_KEEP=1             keep the platform, database and files; the
#                                    exports needed to rerun single files against
#                                    it are written to $WORK/env (mode 600)
set -uo pipefail
cd "$(dirname "$0")"
E2E_DIR=$(pwd)
ROOT=$(cd .. && pwd)

PORT=${MUSELOOP_E2E_LOCAL_PORT:-18090}
WORK=$(mktemp -d /tmp/museloop-e2e-local.XXXXXX)
BASE=http://127.0.0.1:$PORT
PID=

teardown() {
  if [ "${MUSELOOP_E2E_KEEP:-0}" = 1 ]; then
    echo "MUSELOOP_E2E_KEEP=1: platform $BASE (pid $PID) and $WORK left in place; source $WORK/env to rerun"
    return
  fi
  [ -n "$PID" ] && kill "$PID" 2>/dev/null
  rm -rf "$WORK"
}
trap teardown EXIT

if curl -s -o /dev/null --max-time 2 "$BASE/api/health"; then
  echo "port $PORT is already serving something; set MUSELOOP_E2E_LOCAL_PORT" >&2
  exit 1
fi

echo "== build $ROOT"
(cd "$ROOT" && go build -o "$WORK/museloop" ./cmd/museloop && go build -o "$WORK/museloop-runner" ./cmd/museloop-runner) || exit 1

echo "== platform on $BASE"
HOST_IP=$(hostname -I 2>/dev/null | awk '{print $1}')
# MUSELOOP_LOCAL_LOGIN_USER enables the loopback-only acceptance login, so the
# session-only endpoints (personal API tokens, logout) can be exercised.
# Chat Bot secrets are sealed with MUSELOOP_CREDENTIAL_KEYS; without a key
# saving a Bot answers 503 credential_key_missing.
MUSELOOP_SESSION_SECRET=$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n') \
MUSELOOP_CREDENTIAL_KEYS="e2e:$(head -c 32 /dev/urandom | base64 | tr -d '\n')" \
MUSELOOP_PROJECT_CREDENTIAL_KEY="$(head -c 32 /dev/urandom | base64 | tr -d '\n')" \
MUSELOOP_AUTH_REQUIRED=true \
MUSELOOP_LOCAL_LOGIN_USER=e2e-local \
MUSELOOP_RUNNER_BINARY="$WORK/museloop-runner" \
MUSELOOP_PLATFORM_MCP_URL="http://${HOST_IP:-127.0.0.1}:$PORT" \
  "$WORK/museloop" -addr "0.0.0.0:$PORT" -workspaces "$WORK/workspaces" -data-dir "$WORK/data" >"$WORK/platform.log" 2>&1 &
PID=$!
for _ in $(seq 60); do curl -sf "$BASE/api/health" >/dev/null && break; sleep 1; done
if ! curl -sf "$BASE/api/health" >/dev/null || ! kill -0 "$PID" 2>/dev/null; then
  tail -30 "$WORK/platform.log"
  exit 1
fi

echo "== seed"
new_token() { echo "afp_$(head -c 32 /dev/urandom | base64 | tr '+/' '-_' | tr -d '=\n')"; }
TOKEN=$(new_token)
HASH=$(printf %s "$TOKEN" | sha256sum | cut -d' ' -f1)
# User B is an ordinary (non-admin) user for the authorization scenarios.
TOKEN_B=$(new_token)
HASH_B=$(printf %s "$TOKEN_B" | sha256sum | cut -d' ' -f1)
TOKEN="$TOKEN" TOKEN_B="$TOKEN_B" HASH="$HASH" HASH_B="$HASH_B" python3 - "$WORK/data/museloop.db" <<'PY' || exit 1
import os, sqlite3, sys

db = sqlite3.connect(sys.argv[1])
db.executescript("""
INSERT INTO users (id, staff_id, login_name, chinese_name, platform_role, created_at, updated_at)
  VALUES (900001, 900001, 'e2e-local', 'E2E 本地', 'admin', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
         (900002, 900002, 'e2e-local-b', 'E2E 本地 B', '', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP);
""")
for token_id, user_id, name, token, token_hash in (
    ('tok-e2e-local', 900001, 'e2e-local', os.environ['TOKEN'], os.environ['HASH']),
    ('tok-e2e-local-b', 900002, 'e2e-local-b', os.environ['TOKEN_B'], os.environ['HASH_B']),
):
    db.execute(
        "INSERT INTO api_tokens (id, user_id, name, prefix, token_hash, expires_at, created_at)"
        " VALUES (?, ?, ?, ?, ?, datetime('now', '+1 day'), CURRENT_TIMESTAMP)",
        (token_id, user_id, name, token[:12], token_hash),
    )
db.commit()
PY
export MUSELOOP_E2E_EXECUTOR=${MUSELOOP_E2E_EXECUTOR:-codebuddy}
if [ -n "${MUSELOOP_E2E_CLI_KEY:-}" ] || { [ "$MUSELOOP_E2E_EXECUTOR" = codebuddy ] && [ -n "${MUSELOOP_E2E_CODEBUDDY_API_KEY:-}" ]; }; then
  # Seed disposable credentials through the environment, never as an argument.
  if ! python3 - "$WORK/data/museloop.db" <<'PY_CLI' >/dev/null 2>&1
import json
import os
import sqlite3
import sys

db = sqlite3.connect(sys.argv[1])
executor = os.environ["MUSELOOP_E2E_EXECUTOR"]
key = os.environ.get("MUSELOOP_E2E_CLI_KEY", "") or os.environ.get("MUSELOOP_E2E_CODEBUDDY_API_KEY", "")
base = os.environ.get("MUSELOOP_E2E_CLI_BASE_URL", "")
if executor == "codebuddy":
    fields = {"codebuddy_api_key": key, "codebuddy_internet_environment": os.environ.get("MUSELOOP_E2E_CODEBUDDY_INTERNET", "")}
elif executor in ("codex", "claude"):
    prefix = "codex" if executor == "codex" else "claude_code"
    fields = {prefix + "_api_key": key, prefix + "_base_url": base}
elif executor in ("opencode", "cursor", "agy", "kimi", "pi", "dsh", "zcode"):
    fields = {"agent_cli_credentials": json.dumps({executor: {"apiKey": key, "baseUrl": base}})}
else:
    raise SystemExit("Unsupported model executor")
columns = ", ".join(fields)
marks = ", ".join("?" for _ in fields)
db.execute(
    f"INSERT INTO user_configs (user_id, {columns}, created_at, updated_at)"
    f" VALUES (900001, {marks}, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)",
    tuple(fields.values()),
)
db.commit()
PY_CLI
  then
    echo "Seeding the selected CLI credential failed." >&2
    exit 1
  fi
else
  export MUSELOOP_E2E_MODEL=0
fi
unset MUSELOOP_E2E_CODEBUDDY_API_KEY MUSELOOP_E2E_CLI_KEY

api() {
  local code
  code=$(curl -s -o "$WORK/seed.out" -w '%{http_code}' -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
    -X "$1" "$BASE$2" --data-raw "$3")
  case "$code" in 2??) ;; *) echo "seed $1 $2 failed ($code): $(cat "$WORK/seed.out" 2>/dev/null)"; exit 1 ;; esac
}
api POST /api/projects '{"id":"e2e-auto","key":"E2E","name":"E2E 自动化测试（勿用）","color":"#8b5cf6","ownerId":900001}'

REPO="$WORK/repo"
mkdir -p "$REPO/src" && git -C "$REPO/src" init -q -b main &&
  echo baseline >"$REPO/src/README.md" &&
  git -C "$REPO/src" -c user.name=e2e -c user.email=e2e@local add README.md &&
  git -C "$REPO/src" -c user.name=e2e -c user.email=e2e@local commit -qm baseline &&
  git clone -q --bare "$REPO/src" "$REPO/remote.git" || exit 1

export MUSELOOP_E2E_BASE=$BASE MUSELOOP_E2E_TOKEN=$TOKEN MUSELOOP_E2E_TOKEN_B=$TOKEN_B
export MUSELOOP_E2E_REPO_CLONE_URL="$REPO/remote.git" MUSELOOP_E2E_REPO_BRANCH=main
export MUSELOOP_E2E_MODEL_SANDBOX=${MUSELOOP_E2E_MODEL_SANDBOX:-e2e-native}
# A fresh database has no data-rich project to tour; tour the e2e project.
export MUSELOOP_E2E_VIEW_PROJECT=${MUSELOOP_E2E_VIEW_PROJECT:-e2e-auto}
if [ "${MUSELOOP_E2E_KEEP:-0}" = 1 ]; then
  (umask 077 && printf 'export MUSELOOP_E2E_BASE=%q MUSELOOP_E2E_TOKEN=%q MUSELOOP_E2E_TOKEN_B=%q MUSELOOP_E2E_REPO_CLONE_URL=%q MUSELOOP_E2E_REPO_BRANCH=main MUSELOOP_E2E_MODEL_SANDBOX=%q MUSELOOP_E2E_MODEL=%q MUSELOOP_E2E_VIEW_PROJECT=%q MUSELOOP_E2E_EXECUTOR=%q MUSELOOP_E2E_MODEL_ID=%q\n' \
    "$BASE" "$TOKEN" "$TOKEN_B" "$MUSELOOP_E2E_REPO_CLONE_URL" "$MUSELOOP_E2E_MODEL_SANDBOX" "${MUSELOOP_E2E_MODEL:-1}" "$MUSELOOP_E2E_VIEW_PROJECT" "$MUSELOOP_E2E_EXECUTOR" "${MUSELOOP_E2E_MODEL_ID:-}" >"$WORK/env")
fi

status=0
run_api() {
  local files=("$@")
  [ ${#files[@]} -gt 0 ] || files=('api/*.test.mjs')
  node --test --test-concurrency=1 --test-reporter=spec "${files[@]}" || status=1
}
case "${1:-api}" in
  api) run_api ;;
  all) run_api; npx playwright test || status=1 ;;
  *) run_api "$@" ;;
esac
exit $status
