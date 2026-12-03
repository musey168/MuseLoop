#!/usr/bin/env bash
# Explicit local installation, schema initialization and catalog installation.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/configure.sh
set -a
source .env
set +a
mkdir -p .local/bin .local/workspaces
bash scripts/build-binaries.sh
if [[ ! -f .local/admin-password ]]; then
  (umask 077; python3 -c 'import secrets; print(secrets.token_urlsafe(18))' > .local/admin-password)
fi
.local/bin/museloop-account -user admin -admin < .local/admin-password
bash scripts/install-schema-extensions.sh
port="${MUSELOOP_HTTP_PORT:-8090}"
printf 'Open http://localhost:%s — account: admin — password: %s\n' "$port" "$(cat .local/admin-password)"
export MUSELOOP_RUNNER_BINARY="$PWD/.local/bin/museloop-runner-{os}-{arch}"
export MUSELOOP_GATE_MCP_BINARY="$PWD/.local/bin/museloop-gate-mcp-{os}-{arch}"
printf '%s\n' "$$" > .local/platform.pid
exec .local/bin/museloop -addr "${MUSELOOP_BIND:-0.0.0.0}:$port" -workspaces "$PWD/.local/workspaces"
