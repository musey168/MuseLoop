#!/usr/bin/env bash
# 把后端运行时打进 MuseLoop.app，让 App 自己闭环：
#   Contents/Resources/runtime/python   可重定位的 CPython + CAO 全部依赖 + CAO Web 界面
#   Contents/Resources/runtime/herdr    Herdr Core.app（终端后端）
#   Contents/Resources/bin/*            启动器（路径全部相对自己算，不写死任何机器）
#   Contents/Resources/Licenses/*       随包带的许可证与声明
#
# C 端产品不假设用户机器上装过 CAO / herdr-core，也不回落到 PATH 上的安装：
# App 只用自带的这一份（用户 2026-12-18）。
#
# 用法：scripts/bundle-runtime.sh [APP 路径]
#   默认 $ROOT/.build/package/MuseLoop.app
# 取材来源可用环境变量覆盖（打包机换源时用）：
#   MUSELOOP_BUNDLE_CAO_SERVER  cao-server 入口脚本（默认取 PATH 上的）
#   MUSELOOP_BUNDLE_HERDR_APP   Herdr Core.app（默认从 hc 的真实路径反推）
#   MUSELOOP_BUNDLE_CAO_VERSION 干净源要装的 CAO 版本（默认取本机装的那版）
#   MUSELOOP_BUNDLE_SOURCE      clean（默认，从上游发布包重装一份原样的）
#                               local（直接用打包机上那份，只用于开发时快速迭代）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:-$ROOT/.build/package/MuseLoop.app}"
RES="$APP/Contents/Resources"

if [[ ! -d "$APP/Contents" ]]; then
  echo "找不到 App 包：${APP}（先跑 scripts/package-app.sh 的组装步骤）" >&2
  exit 1
fi

realpath_py() { /usr/bin/python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1"; }

# ---- 取材：CAO 的 Python 运行时 ------------------------------------------------
CAO_SERVER_SRC="${MUSELOOP_BUNDLE_CAO_SERVER:-$(command -v cao-server || true)}"
if [[ -z "$CAO_SERVER_SRC" || ! -e "$CAO_SERVER_SRC" ]]; then
  echo "打包机上也找不到 cao-server，没法取材。用 MUSELOOP_BUNDLE_CAO_SERVER 指定。" >&2
  exit 1
fi
VENV_ROOT="$(cd "$(dirname "$(realpath_py "$CAO_SERVER_SRC")")/.." && pwd)"
SITE_PACKAGES="$(ls -d "$VENV_ROOT"/lib/python*/site-packages 2>/dev/null | head -1 || true)"
if [[ -z "$SITE_PACKAGES" || ! -d "$SITE_PACKAGES/cli_agent_orchestrator" ]]; then
  echo "在 $VENV_ROOT 里找不到 CAO 的 site-packages" >&2
  exit 1
fi
CAO_VERSION="$(ls -d "$SITE_PACKAGES"/cli_agent_orchestrator-*.dist-info 2>/dev/null | head -1 | sed -E 's/.*cli_agent_orchestrator-([0-9][^-]*)\.dist-info/\1/')"
CAO_VERSION="${MUSELOOP_BUNDLE_CAO_VERSION:-$CAO_VERSION}"

# venv 的 python 是指向 uv 托管的独立 Python 的符号链接；那一份自带标准库且可重定位。
PY_REAL="$(realpath_py "$VENV_ROOT/bin/python")"
PY_PREFIX="$(cd "$(dirname "$PY_REAL")/.." && pwd)"
# site-packages 的上一级目录名就是版本目录，例如 python3.14
PY_VERSION="$(basename "$(dirname "$SITE_PACKAGES")")"
if [[ ! -x "$PY_PREFIX/bin/python3" && ! -x "$PY_PREFIX/bin/python" ]]; then
  echo "Python 前缀不对：$PY_PREFIX" >&2
  exit 1
fi

# ---- 干净源 --------------------------------------------------------------------
# 打包机上那份 CAO 可能被改过（本机就有人往 web_ui 里塞过注入文件）。
# 产品里带的上游代码必须是原样的：上游会持续更新，我们不给它打补丁。
BUNDLE_SOURCE="${MUSELOOP_BUNDLE_SOURCE:-clean}"
CLEAN_VENV=""
if [[ "$BUNDLE_SOURCE" == "clean" ]]; then
  if [[ -z "$CAO_VERSION" ]]; then
    echo "认不出本机 CAO 的版本，用 MUSELOOP_BUNDLE_CAO_VERSION 指定" >&2
    exit 1
  fi
  CLEAN_VENV="$(mktemp -d /tmp/museloop-clean-venv.XXXXXX)"
  echo "==> 从上游发布包装一份干净的 CAO ${CAO_VERSION}"
  "$PY_PREFIX/bin/python3" -m venv "$CLEAN_VENV/venv"
  "$CLEAN_VENV/venv/bin/python" -m pip install --quiet --disable-pip-version-check \
    "cli-agent-orchestrator==${CAO_VERSION}"
  SITE_PACKAGES="$CLEAN_VENV/venv/lib/$PY_VERSION/site-packages"
  if [[ ! -f "$SITE_PACKAGES/cli_agent_orchestrator/web_ui/index.html" ]]; then
    echo "干净源里没有 CAO 的 Web 界面：$SITE_PACKAGES" >&2
    exit 1
  fi
elif [[ "$BUNDLE_SOURCE" != "local" ]]; then
  echo "MUSELOOP_BUNDLE_SOURCE 只能是 clean 或 local" >&2
  exit 1
fi

# ---- 取材：herdr-core ----------------------------------------------------------
if [[ -n "${MUSELOOP_BUNDLE_HERDR_APP:-}" ]]; then
  HERDR_APP="$MUSELOOP_BUNDLE_HERDR_APP"
else
  HC_SRC="$(command -v hc || command -v herdr-core || true)"
  if [[ -z "$HC_SRC" ]]; then
    echo "打包机上也找不到 hc，没法取材。用 MUSELOOP_BUNDLE_HERDR_APP 指定。" >&2
    exit 1
  fi
  # .../Herdr Core.app/Contents/MacOS/herdr-core -> 往上两层就是 .app
  HERDR_APP="$(cd "$(dirname "$(realpath_py "$HC_SRC")")/../.." && pwd)"
fi
if [[ ! -x "$HERDR_APP/Contents/MacOS/herdr-core" ]]; then
  echo "herdr-core 的 App 包不对：$HERDR_APP" >&2
  exit 1
fi

echo "==> 自带后端运行时"
echo "    CAO site-packages <- $SITE_PACKAGES"
echo "    Python            <- $PY_PREFIX"
echo "    herdr-core        <- $HERDR_APP"

mkdir -p "$RES/runtime" "$RES/bin" "$RES/Licenses"

# 干净源装到的依赖版本记下来：复现与排查都靠它。
if [[ -n "$CLEAN_VENV" ]]; then
  "$CLEAN_VENV/venv/bin/python" -m pip freeze > "$RES/Licenses/CAO-requirements.txt" 2>/dev/null || true
fi

# 每次重打都从干净目录开始，免得上一轮的残留混进来。
for stale in "$RES/runtime/python" "$RES/runtime/herdr"; do
  if [[ -e "$stale" ]]; then
    find "$stale" -mindepth 1 -delete
    rmdir "$stale"
  fi
done

cp -R "$PY_PREFIX" "$RES/runtime/python"
# CAO 的依赖装进这份 Python 自己的 site-packages：这样启动器不用设 PYTHONPATH。
cp -R "$SITE_PACKAGES/." "$RES/runtime/python/lib/$PY_VERSION/site-packages/"
mkdir -p "$RES/runtime/herdr"
cp -R "$HERDR_APP" "$RES/runtime/herdr/Herdr Core.app"

# ---- 启动器 --------------------------------------------------------------------
# 约定：$RES/bin 里的脚本只依赖自己的位置；运行时与数据目录由 App 决定（见 CaoRuntime.swift）。
write_cao_launcher() {
  local name="$1" entry="$2"
  cat > "$RES/bin/$name" <<LAUNCHER
#!/bin/sh
# 自带 CAO 的启动器（${name}）。路径全部从本文件位置算出来，不写死任何一台机器。
RES="\$(cd "\$(dirname "\$0")/.." && pwd)"
PATH="\$RES/bin:\$PATH"
export PATH
exec "\$RES/runtime/python/bin/python3" -c 'import sys
from $entry import main
sys.exit(main())' "\$@"
LAUNCHER
  chmod +x "$RES/bin/$name"
}

write_cao_launcher cao-mcp-server cli_agent_orchestrator.mcp_server.server
write_cao_launcher cao-ops-mcp-server cli_agent_orchestrator.ops_mcp_server.server

# cao-server 单独给一份带看门狗的：App（父进程）没了就把后端和我们自己那个 core 一起收掉，
# 不留后台进程。App 正常退出时也会主动 terminate 它，两条路都走同一个收尾。
cat > "$RES/bin/cao-server" <<'LAUNCHER'
#!/bin/sh
# 自带 CAO 的启动器（cao-server）+ 看门狗。路径全部从本文件位置算出来，不写死任何一台机器。
RES="$(cd "$(dirname "$0")/.." && pwd)"
PATH="$RES/bin:$PATH"
export PATH
PARENT="${MUSELOOP_PARENT_PID:-}"

"$RES/runtime/python/bin/python3" -c 'import sys
from cli_agent_orchestrator.api.main import main
sys.exit(main())' "$@" &
CHILD=$!

cleanup() {
  kill "$CHILD" 2>/dev/null
  wait "$CHILD" 2>/dev/null
  # core 是 CAO 用自带 hc 拉起来的；按 App 自己的会话名收掉，不碰用户自己的会话。
  if [ -n "${CAO_HERDR_APP_SESSION:-}" ]; then
    HC_SESSION="$CAO_HERDR_APP_SESSION" "$RES/bin/hc" server stop --json >/dev/null 2>&1
  fi
}
trap cleanup EXIT
trap 'exit 0' INT TERM

if [ -n "$PARENT" ]; then
  while kill -0 "$CHILD" 2>/dev/null && kill -0 "$PARENT" 2>/dev/null; do
    sleep 1
  done
else
  wait "$CHILD"
fi
LAUNCHER
chmod +x "$RES/bin/cao-server"

# cao 的入口是 click 的 cli()，不是 main()：单独给一份。
cat > "$RES/bin/cao" <<'EOF'
#!/bin/sh
RES="$(cd "$(dirname "$0")/.." && pwd)"
PATH="$RES/bin:$PATH"
export PATH
exec "$RES/runtime/python/bin/python3" -c 'import sys
from cli_agent_orchestrator.cli.main import cli
sys.exit(cli())' "$@"
EOF
chmod +x "$RES/bin/cao"

for name in hc herdr-core; do
  cat > "$RES/bin/$name" <<'EOF'
#!/bin/sh
# 自带 herdr-core 的启动器。herdr-core 必须连它自己的 App 包一起跑（Info.plist、签名都在包里）。
RES="$(cd "$(dirname "$0")/.." && pwd)"
exec "$RES/runtime/herdr/Herdr Core.app/Contents/MacOS/herdr-core" "$@"
EOF
  chmod +x "$RES/bin/$name"
done

# ---- 许可证 --------------------------------------------------------------------
CAO_DIST_INFO="$(ls -d "$SITE_PACKAGES"/cli_agent_orchestrator-*.dist-info | head -1)"
cp "$CAO_DIST_INFO/licenses/LICENSE" "$RES/Licenses/CAO-LICENSE" 2>/dev/null || true
cp "$CAO_DIST_INFO/licenses/NOTICE" "$RES/Licenses/CAO-NOTICE" 2>/dev/null || true

# 第三方 Python 依赖的许可证：逐个 dist-info 收，Apache/MIT 都要求随分发带上。
mkdir -p "$RES/Licenses/python"
for dist in "$SITE_PACKAGES"/*.dist-info; do
  name="$(basename "$dist" .dist-info)"
  for lic in "$dist"/LICENSE "$dist"/LICENSE.txt "$dist"/LICENSE.md "$dist"/NOTICE "$dist"/licenses/*; do
    [[ -f "$lic" ]] || continue
    cp "$lic" "$RES/Licenses/python/${name}--$(basename "$lic")" 2>/dev/null || true
  done
done

# herdr-core 的安装目录里不带许可证文件；同门的 Herdr.app 里有一份，优先用它。
for src in "/Applications/Herdr.app/Contents/Resources/LICENSE" "/Applications/Herdr.app/Contents/Resources/THIRD-PARTY-NOTICES"; do
  if [[ -f "$src" ]]; then
    cp "$src" "$RES/Licenses/Herdr-$(basename "$src")"
  fi
done
if [[ ! -f "$RES/Licenses/Herdr-LICENSE" ]]; then
  echo "    警告：没找到 herdr-core 的许可证文件，公开发布前必须补上（安装包里没有）" >&2
fi

# Python 自己的许可证。
for src in "$PY_PREFIX/lib/$PY_VERSION/LICENSE.txt" "$PY_PREFIX/LICENSE.txt"; do
  if [[ -f "$src" ]]; then
    cp "$src" "$RES/Licenses/Python-LICENSE.txt"
    break
  fi
done

# ---- 自检：启动器必须能在「什么都没装」的干净环境里跑起来 ----------------------
echo "==> 自检自带运行时"
PROBE_HOME="$(mktemp -d /tmp/museloop-bundle-probe.XXXXXX)"
if ! env -i HOME="$PROBE_HOME" PATH=/usr/bin:/bin:/usr/sbin:/sbin CAO_HOME_DIR="$PROBE_HOME/cao" \
    "$RES/bin/cao-server" --help >/dev/null 2>&1; then
  echo "自带 cao-server 起不来（干净环境下 --help 都失败）" >&2
  exit 1
fi
if ! env -i HOME="$PROBE_HOME" PATH=/usr/bin:/bin:/usr/sbin:/sbin \
    "$RES/bin/hc" --version >/dev/null 2>&1; then
  echo "自带 hc 起不来" >&2
  exit 1
fi
echo "    cao-server / hc 在干净环境里都能跑"

du -sh "$RES/runtime/python" "$RES/runtime/herdr" | sed 's/^/    /'
echo "==> 自带后端运行时完成"
