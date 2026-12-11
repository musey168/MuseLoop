#!/usr/bin/env bash
# 安装 museloop devcontainer feature。
#
# 用法（feature 默认会带上这些环境变量）：
#   VERSION=latest WEBUI=false AUTOSTART=false PORT=9889 bash install.sh

set -euo pipefail

REPO_URL="${REPO_URL:-https://github.com/musey168/museloop.git}"
VERSION="${VERSION:-latest}"
WEBUI="${WEBUI:-false}"
AUTOSTART="${AUTOSTART:-false}"
PORT="${PORT:-9889}"

INSTALL_ROOT="/usr/local/share/museloop"
REPO_DIR="${INSTALL_ROOT}/repo"

AUTOSTART_DEFAULT="${AUTOSTART}"
PORT_DEFAULT="${PORT}"

echo "安装 museloop（来源 ${REPO_URL}，版本 ${VERSION}）"

apt_update() {
    command -v apt-get >/dev/null 2>&1 || return 1
    apt-get update
    apt-get install -y --no-install-recommends git ca-certificates build-essential
}

apk_update() {
    command -v apk >/dev/null 2>&1 || return 1
    apk add --no-cache git ca-certificates build-base
}

if ! apt_update; then
    if ! apk_update; then
        echo "这个 feature 需要 apt-get 或 apk 里的一个" >&2
        exit 1
    fi
fi

pip_install_editable() {
    python3 -m pip install --no-cache-dir --break-system-packages -e "${REPO_DIR}"
}

install_python() {
    python3 -m pip install --no-cache-dir --break-system-packages --upgrade pip
    pip_install_editable
}

install_python

if [ "${WEBUI}" = "true" ]; then
    cd "${REPO_DIR}/web"
    npm ci
    npm run build
fi

mkdir -p "${INSTALL_ROOT}/home"

# 入口脚本里用 ${VAR:-默认} 的写法，保证运行时展开而不是安装时就把值写死。
cat << 'EOF' > "${INSTALL_ROOT}/entrypoint.sh"
#!/usr/bin/env bash
set -euo pipefail

AUTOSTART_VALUE="${AUTOSTART:-$AUTOSTART_DEFAULT}"
PORT_VALUE="${PORT:-$PORT_DEFAULT}"

if [ "${AUTOSTART_VALUE}" = "true" ]; then
    exec museloop-server --port "${PORT_VALUE}"
fi

exec "$@"
EOF
chmod +x "${INSTALL_ROOT}/entrypoint.sh"

echo "museloop 装好了："
museloop --help >/dev/null
museloop-server --help >/dev/null
