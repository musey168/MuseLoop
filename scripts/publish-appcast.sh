#!/usr/bin/env bash
# 生成 Sparkle 2 的 appcast（自动更新清单，票 #82）。
#
# 用法：
#   scripts/publish-appcast.sh --artifact .build/package/MuseLoop-0.1.0.dmg \
#       --updates-dir .build/updates --base-url https://updates.example.com/museloop/
#
# 环境变量：
#   MUSELOOP_SPARKLE_KEY   EdDSA 私钥路径（默认 ~/.config/museloop/sparkle/EdDSA.key）
#
# 产出：
#   <updates-dir>/appcast.xml（已用 EdDSA 私钥签名，Sparkle 2 要求 appcast 必须签名）
#
# 依赖：Sparkle 官方命令行工具 generate_appcast / sign_update。
# 工具从 Sparkle 官方发布包下载并校验 sha256（版本与 app/Package.swift 里锁的一致）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SPARKLE_VERSION="2.11.0"
SPARKLE_URL="https://github.com/sparkle-project/Sparkle/releases/download/${SPARKLE_VERSION}/Sparkle-for-Swift-Package-Manager.zip"
SPARKLE_SHA256="f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"
TOOLS_DIR="$ROOT/.build-tools/sparkle"

ARTIFACT=""
UPDATES_DIR="$ROOT/.build/updates"
BASE_URL=""
KEY_PATH="${MUSELOOP_SPARKLE_KEY:-$HOME/.config/museloop/sparkle/EdDSA.key}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --artifact) ARTIFACT="$2"; shift 2 ;;
    --updates-dir) UPDATES_DIR="$2"; shift 2 ;;
    --base-url) BASE_URL="$2"; shift 2 ;;
    --key) KEY_PATH="$2"; shift 2 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

if [[ -z "$ARTIFACT" || -z "$BASE_URL" ]]; then
  echo "用法：scripts/publish-appcast.sh --artifact <zip|dmg> --base-url <https://.../> [--updates-dir DIR] [--key PATH]" >&2
  exit 2
fi
if [[ ! -f "$ARTIFACT" ]]; then
  echo "错误：找不到更新包：$ARTIFACT" >&2
  exit 2
fi
if [[ ! -f "$KEY_PATH" ]]; then
  echo "错误：找不到 EdDSA 私钥：$KEY_PATH" >&2
  echo "      先跑：swift scripts/sparkle-keygen.swift --out $KEY_PATH" >&2
  exit 2
fi

ensure_tools() {
  if [[ -x "$TOOLS_DIR/bin/generate_appcast" && -x "$TOOLS_DIR/bin/sign_update" ]]; then
    return 0
  fi
  # SwiftPM 解依赖时已经把官方命令行工具放在 artifacts 里了，优先用它（省一次下载）。
  local resolved
  resolved="$(find "$ROOT/app/.build/artifacts" -maxdepth 5 -type f -name generate_appcast -perm +111 2>/dev/null | head -1)"
  if [[ -n "$resolved" ]]; then
    echo "==> 用 SwiftPM 已解析的 Sparkle 工具：$(dirname "$resolved")"
    mkdir -p "$TOOLS_DIR/bin"
    cp "$(dirname "$resolved")/generate_appcast" "$(dirname "$resolved")/sign_update" "$TOOLS_DIR/bin/"
    chmod +x "$TOOLS_DIR/bin/generate_appcast" "$TOOLS_DIR/bin/sign_update"
    return 0
  fi
  echo "==> 下载 Sparkle $SPARKLE_VERSION 命令行工具"
  mkdir -p "$TOOLS_DIR"
  ZIP="$TOOLS_DIR/sparkle.zip"
  curl -fsSL -o "$ZIP" "$SPARKLE_URL"
  echo "==> 校验 sha256"
  ACTUAL="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
  if [[ "$ACTUAL" != "$SPARKLE_SHA256" ]]; then
    echo "错误：Sparkle 发布包校验和不符（期望 $SPARKLE_SHA256，实得 $ACTUAL）" >&2
    exit 1
  fi
  echo "    $ACTUAL"
  unzip -o -q "$ZIP" 'bin/*' -d "$TOOLS_DIR"
  chmod +x "$TOOLS_DIR/bin/generate_appcast" "$TOOLS_DIR/bin/sign_update"
}

ensure_tools

mkdir -p "$UPDATES_DIR"
ARTIFACT_NAME="$(basename "$ARTIFACT")"
if [[ ! -f "$UPDATES_DIR/$ARTIFACT_NAME" ]]; then
  cp "$ARTIFACT" "$UPDATES_DIR/$ARTIFACT_NAME"
fi

echo "==> 生成 appcast：$UPDATES_DIR/appcast.xml"
"$TOOLS_DIR/bin/generate_appcast" "$UPDATES_DIR" \
  -o "$UPDATES_DIR/appcast.xml" \
  --ed-key-file "$KEY_PATH" \
  --download-url-prefix "$BASE_URL"

# generate_appcast 复用旧 appcast 时不会重新签名，所以这里统一再签一次：
# Sparkle 2 的 appcast 必须带 EdDSA 签名，否则 App 端（SURequireSignedFeed=true）不认。
echo "==> 给 appcast 签名（Sparkle 2 要求 appcast 带签名）"
"$TOOLS_DIR/bin/sign_update" "$UPDATES_DIR/appcast.xml" --ed-key-file "$KEY_PATH"

echo "==> appcast 头几行"
head -20 "$UPDATES_DIR/appcast.xml"
echo
echo "==> 用公钥验证 appcast 签名"
"$TOOLS_DIR/bin/sign_update" "$UPDATES_DIR/appcast.xml" --verify --ed-key-file "$KEY_PATH"
echo "==> appcast 签名验证通过：$UPDATES_DIR/appcast.xml"
