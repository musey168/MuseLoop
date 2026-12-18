#!/usr/bin/env bash
# 把后端运行时（CAO + herdr-core）打进 App 的 Contents/Resources。
#
# 为什么必须有这个脚本：C 端产品不能假设用户机器上装过 CAO 与 herdr-core
#（用户 2026-12-18：「别人下载这个 App 也要能直接用」）。
#
# 本机形态（2026-12-18 实测）：
#   ~/.local/bin/cao-server  -> 70 字节的 Python 入口脚本，shebang 指向
#                               ~/.local/share/uv/tools/cli-agent-orchestrator/bin/python
#   uv 工具环境              -> 156MB（含 Python 与全部依赖、Web 界面）
#   ~/.local/bin/hc          -> 符号链接到 Herdr Core.app 里的 Mach-O 二进制
# 只拷那个 70 字节脚本到别的机器上跑不起来（shebang 写死了本机路径），
# 所以这里带的是「可重定位的 Python 运行时 + CAO 包 + herdr-core 二进制」。
#
# 用法：scripts/bundle-runtime.sh [--app PATH]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app) APP="$2"; shift 2 ;;
    *) APP="$1"; shift ;;
  esac
done
APP="${APP:-$ROOT/.build/package/MuseLoop.app}"

if [[ ! -d "$APP/Contents/Resources" ]]; then
  echo "找不到 App 目录：$APP（先跑 scripts/package-app.sh）" >&2
  exit 1
fi

RES="$APP/Contents/Resources"
RUNTIME="$RES/runtime"
BIN="$RES/bin"
LICENSES="$RES/Licenses"

say() { printf '    %s\n' "$*"; }

# ---------------------------------------------------------------- 找源目录

# CAO 的 uv 工具环境：先跟着 PATH 上的 cao-server 符号链接找，找不到再看默认位置。
cao_entry="${MUSELOOP_CAO_ENTRY:-}"
if [[ -z "$cao_entry" ]]; then
  cao_entry="$(command -v cao-server 2>/dev/null || true)"
fi
if [[ -z "$cao_entry" ]]; then
  for candidate in "$HOME/.local/bin/cao-server" "/usr/local/bin/cao-server"; do
    [[ -e "$candidate" ]] && cao_entry="$candidate" && break
  done
fi
if [[ -z "$cao_entry" ]]; then
  echo "找不到 cao-server，无法打包 CAO 运行时（可用 MUSELOOP_CAO_ENTRY 指定）" >&2
  exit 1
fi
cao_entry="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$cao_entry")"
CAO_TOOL_DIR="${MUSELOOP_CAO_TOOL_DIR:-$(cd "$(dirname "$cao_entry")/.." && pwd -P)}"
[[ -d "$CAO_TOOL_DIR/lib" ]] || {
  echo "CAO 工具环境不对：$CAO_TOOL_DIR" >&2
  exit 1
}

# 工具环境里的 python 是符号链接，指向 uv 管的独立 Python 安装目录（可重定位）。
tool_python="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$CAO_TOOL_DIR/bin/python")"
CAO_PYTHON_DIR="${MUSELOOP_CAO_PYTHON_DIR:-$(cd "$(dirname "$tool_python")/.." && pwd -P)}"
[[ -x "$CAO_PYTHON_DIR/bin/python3.14" ]] || {
  echo "找不到可用的 Python 运行时：$CAO_PYTHON_DIR/bin/python3.14" >&2
  exit 1
}

# site-packages：工具环境里那个（CAO 与全部依赖都在里面）。
CAO_SITE_PACKAGES="${MUSELOOP_CAO_SITE_PACKAGES:-}"
if [[ -z "$CAO_SITE_PACKAGES" ]]; then
  CAO_SITE_PACKAGES="$(ls -d "$CAO_TOOL_DIR"/lib/python3.*/site-packages 2>/dev/null | head -1 || true)"
fi
[[ -d "$CAO_SITE_PACKAGES" ]] || {
  echo "找不到 CAO 的 site-packages：$CAO_TOOL_DIR" >&2
  exit 1
}

# herdr-core：本体是 Herdr Core.app 里的 Mach-O 二进制。
herdr_bin="${MUSELOOP_HERDR_CORE_BIN:-}"
if [[ -z "$herdr_bin" ]]; then
  hc_path="$(command -v hc 2>/dev/null || true)"
  [[ -n "$hc_path" ]] && herdr_bin="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$hc_path")"
fi
if [[ -z "$herdr_bin" || ! -x "$herdr_bin" ]]; then
  echo "找不到 herdr-core 二进制（可用 MUSELOOP_HERDR_CORE_BIN 指定）" >&2
  exit 1
fi
# 二进制在 <App>/Contents/MacOS/herdr-core，反推 App 包。
HERDR_APP="${MUSELOOP_HERDR_CORE_APP:-$(cd "$(dirname "$herdr_bin")/../.." && pwd -P)}"
[[ -d "$HERDR_APP" ]] || {
  echo "herdr-core 的 App 包不对：$HERDR_APP" >&2
  exit 1
}

say "CAO 工具环境：$CAO_TOOL_DIR"
say "Python 运行时：$CAO_PYTHON_DIR"
say "site-packages：$CAO_SITE_PACKAGES"
say "herdr-core：$HERDR_APP"

# ---------------------------------------------------------------- 拷贝

mkdir -p "$BIN" "$RUNTIME/cao" "$RUNTIME/herdr-core" "$LICENSES"

echo "==> 拷 Python 运行时（可重定位，砍掉用不上的标准库部分）"
PY_DEST="$RUNTIME/cao/python"
mkdir -p "$PY_DEST"
rsync -a \
  --exclude '/include/' \
  --exclude '/lib/pkgconfig/' \
  --exclude '/lib/libpython3*.dylib' \
  --exclude '/lib/tcl*' \
  --exclude '/lib/tk*' \
  --exclude '/lib/thread*' \
  --exclude '/lib/itcl*' \
  --exclude '/bin/pip*' \
  --exclude '/bin/idle*' \
  --exclude '/bin/pydoc*' \
  --exclude '/lib/python3.*/test/' \
  --exclude '/lib/python3.*/idlelib/' \
  --exclude '/lib/python3.*/tkinter/' \
  --exclude '/lib/python3.*/turtledemo/' \
  --exclude '/lib/python3.*/ensurepip/' \
  --exclude '/lib/python3.*/venv/' \
  --exclude '/lib/python3.*/site-packages/' \
  --exclude '__pycache__/' \
  "$CAO_PYTHON_DIR/" "$PY_DEST/"

echo "==> 拷 CAO 包与依赖"
SP_DEST="$RUNTIME/cao/site-packages"
mkdir -p "$SP_DEST"
rsync -a --exclude '__pycache__/' "$CAO_SITE_PACKAGES/" "$SP_DEST/"

echo "==> 拷 herdr-core"
rsync -a "$HERDR_APP/" "$RUNTIME/herdr-core/$(basename "$HERDR_APP")/"

# ---------------------------------------------------------------- 启动器

echo "==> 生成可重定位启动器"

cat > "$RUNTIME/cao/entry-cao-server.py" <<'PYEOF'
"""CAO 服务入口（从本机 uv 工具环境里的 cao-server 脚本搬过来，去掉了写死路径的 shebang）。"""
import sys

from cli_agent_orchestrator.api.main import main

if __name__ == "__main__":
    if sys.argv[0].endswith("-script.pyw"):
        sys.argv[0] = sys.argv[0][:-11]
    sys.exit(main())
PYEOF

cat > "$BIN/cao-server" <<'SHEOF'
#!/bin/sh
# MuseLoop 自带的 CAO 运行时启动器。
# 靠自身位置找运行时，所以 App 放在哪都能跑（不写死任何绝对路径）。
set -e
BIN_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
RT="$BIN_DIR/../runtime/cao"
PY="$RT/python/bin/python3.14"
if [ ! -x "$PY" ]; then
  echo "MuseLoop 自带的 CAO 运行时缺失：$PY" >&2
  exit 127
fi
: "${HOME:=/tmp}"
PYTHONHOME="$RT/python" \
PYTHONPATH="$RT/site-packages" \
PYTHONNOUSERSITE=1 \
PYTHONPYCACHEPREFIX="$HOME/.cache/museloop/pycache" \
exec "$PY" "$RT/entry-cao-server.py" "$@"
SHEOF

cat > "$BIN/hc" <<'SHEOF'
#!/bin/sh
# MuseLoop 自带的 herdr-core（hc）启动器：靠自身位置找二进制，不写死绝对路径。
set -e
BIN_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
CORE="$BIN_DIR/../runtime/herdr-core/Herdr Core.app/Contents/MacOS/herdr-core"
if [ ! -x "$CORE" ]; then
  echo "MuseLoop 自带的 herdr-core 缺失：$CORE" >&2
  exit 127
fi
exec "$CORE" "$@"
SHEOF

cp "$BIN/hc" "$BIN/herdr-core"
chmod +x "$BIN/cao-server" "$BIN/hc" "$BIN/herdr-core"

# ---------------------------------------------------------------- 许可证

echo "==> 收集许可证"
mkdir -p "$LICENSES/cao" "$LICENSES/herdr-core" "$LICENSES/python"

# CAO：Apache-2.0，许可证与 NOTICE 直接取被打包的那个发行版里的（版本对得上）。
cao_dist="$(ls -d "$CAO_SITE_PACKAGES"/cli_agent_orchestrator-*.dist-info 2>/dev/null | head -1 || true)"
if [[ -n "$cao_dist" && -d "$cao_dist/licenses" ]]; then
  cp "$cao_dist/licenses/LICENSE" "$LICENSES/cao/LICENSE"
  [[ -f "$cao_dist/licenses/NOTICE" ]] && cp "$cao_dist/licenses/NOTICE" "$LICENSES/cao/NOTICE"
fi

# herdr-core：Apache-2.0。第三方声明在二进制里（cargo-about 生成的 notices），抽出来一起带走。
cat > "$LICENSES/herdr-core/NOTICE" <<'EOF'
herdr-core (hc)
Copyright herdr-core contributors
Licensed under the Apache License, Version 2.0.

The bundled binary reports its own license set at runtime:

    hc (herdr-core) is Apache-2.0. It includes the software below.

The full text of those notices is shipped next to this file as
THIRD_PARTY_NOTICES.txt, extracted from the bundled binary.
EOF
if [[ ! -f "$LICENSES/herdr-core/LICENSE" ]]; then
  # Apache-2.0 标准全文：与 CAO 那份逐字一致（同一份许可证文本）。
  [[ -f "$LICENSES/cao/LICENSE" ]] && cp "$LICENSES/cao/LICENSE" "$LICENSES/herdr-core/LICENSE"
fi

# 二进制里自带 cargo-about 生成的完整第三方声明，按标记抽出来随包分发。
notices_bin="$RUNTIME/herdr-core/$(basename "$HERDR_APP")/Contents/MacOS/herdr-core"
if [[ -x "$notices_bin" ]]; then
  # awk 读到结束标记就退出，strings 会收到 SIGPIPE（141），这里当成正常结束。
  { strings -a "$notices_bin" | awk '
    /^hc \(herdr-core\) is Apache-2\.0/ { inside = 1 }
    inside { print }
    /^# hc manual \(herdr-core\)$/ { exit }
  ' > "$LICENSES/herdr-core/THIRD_PARTY_NOTICES.txt"; } || true
  if [[ ! -s "$LICENSES/herdr-core/THIRD_PARTY_NOTICES.txt" ]]; then
    echo "    警告：没能从 herdr-core 二进制里抽出第三方声明" >&2
  fi
fi

# Python：PSF 许可证（随发行版一起装在 lib/python3.x/LICENSE.txt）。
python_license="$(ls "$CAO_PYTHON_DIR"/lib/python3.*/LICENSE.txt 2>/dev/null | head -1 || true)"
if [[ -n "$python_license" ]]; then
  cp "$python_license" "$LICENSES/python/LICENSE.txt"
fi

cat > "$LICENSES/README.md" <<'EOF'
# 第三方组件与许可证

MuseLoop 自带后端运行时，第三方组件的许可证都在这里：

| 组件 | 许可证 | 文件 |
| --- | --- | --- |
| CLI Agent Orchestrator（CAO） | Apache-2.0 | cao/LICENSE、cao/NOTICE |
| herdr-core（hc） | Apache-2.0 | herdr-core/LICENSE、herdr-core/NOTICE、herdr-core/THIRD_PARTY_NOTICES.txt |
| CPython（uv 托管的独立构建） | PSF | python/LICENSE.txt |

第三方依赖（Numpy、SQLAlchemy、cryptography、FastAPI 等）的许可证随各自发行版分发。
EOF

# ---------------------------------------------------------------- 体积报告

echo "==> 体积"
runtime_size=$(du -sh "$RUNTIME" | cut -f1)
say "runtime 总计：$runtime_size"
du -sh "$RUNTIME"/* "$LICENSES" | sed 's/^/    /'

echo "==> 自带后端运行时完成：$BIN"
