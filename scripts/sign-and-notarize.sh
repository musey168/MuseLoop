#!/usr/bin/env bash
# Developer ID 签名 + Apple 公证 + 装订（票 #82）。
#
# 用法：
#   scripts/sign-and-notarize.sh --app .build/package/MuseLoop.app            # 签名 + 公证 + 装订 App
#   scripts/sign-and-notarize.sh --dmg .build/package/MuseLoop-0.1.0.dmg     # 只公证 + 装订 DMG
#   scripts/sign-and-notarize.sh --app X.app --sign-only                     # 只签名，不公证
#
# 环境变量：
#   MUSELOOP_SIGN_IDENTITY    签名身份；默认自动找 "Developer ID Application:"
#   MUSELOOP_NOTARY_PROFILE   notarytool 的 keychain profile 名
#   MUSELOOP_NOTARY_KEY       App Store Connect API 私钥（.p8）路径
#   MUSELOOP_NOTARY_KEY_ID    API key id
#   MUSELOOP_NOTARY_ISSUER    issuer id
#
# 缺身份或缺公证凭据时，脚本会把缺什么写清楚然后退出（退出码 3 = 缺身份，4 = 缺凭据/工具）。
# 不做假身份、不跳过检查后说通过。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

APP_PATH=""
DMG_PATH=""
SIGN_ONLY=0
CHECK_ONLY=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app) APP_PATH="$2"; shift 2 ;;
    --dmg) DMG_PATH="$2"; shift 2 ;;
    --sign-only) SIGN_ONLY=1; shift ;;
    --check-requirements) CHECK_ONLY=1; shift ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

if [[ -z "$APP_PATH" && -z "$DMG_PATH" && "$CHECK_ONLY" != "1" ]]; then
  echo "用法：scripts/sign-and-notarize.sh --app <MuseLoop.app> [--sign-only]" >&2
  echo "      scripts/sign-and-notarize.sh --dmg <file.dmg>" >&2
  exit 2
fi

# ---------------------------------------------------------------- 签名身份
find_identity() {
  if [[ -n "${MUSELOOP_SIGN_IDENTITY:-}" ]]; then
    echo "$MUSELOOP_SIGN_IDENTITY"
    return 0
  fi
  # 只认 Developer ID Application：Apple Development 证书不能对外分发。
  security find-identity -v -p codesigning 2>/dev/null \
    | grep '"Developer ID Application:' \
    | head -1 \
    | sed -E 's/.*"(.*)"/\1/'
}

# 只体检、不动手：把「缺什么」一次说清楚（发布机上先跑这个）。
if [[ "$CHECK_ONLY" == "1" ]]; then
  MISSING=0
  IDENTITY="$(find_identity || true)"
  if [[ -n "$IDENTITY" ]]; then
    echo "[有] Developer ID 签名身份：$IDENTITY"
  else
    echo "[缺] Developer ID Application 签名身份（本机现有身份见下）"
    security find-identity -v -p codesigning 2>/dev/null | sed 's/^/       /' || true
    MISSING=1
  fi
  if command -v notarytool >/dev/null 2>&1 || xcrun --find notarytool >/dev/null 2>&1; then
    echo "[有] notarytool：$(command -v notarytool || xcrun --find notarytool)"
  else
    echo "[缺] notarytool（随完整 Xcode 提供，本机 xcode-select -p = $(xcode-select -p 2>/dev/null || echo 未知)）"
    MISSING=1
  fi
  if [[ -n "${MUSELOOP_NOTARY_PROFILE:-}" ]]; then
    echo "[有] 公证凭据：keychain profile '$MUSELOOP_NOTARY_PROFILE'"
  elif [[ -n "${MUSELOOP_NOTARY_KEY:-}" && -n "${MUSELOOP_NOTARY_KEY_ID:-}" && -n "${MUSELOOP_NOTARY_ISSUER:-}" ]]; then
    echo "[有] 公证凭据：App Store Connect API key（key-id=$MUSELOOP_NOTARY_KEY_ID）"
  else
    echo "[缺] 公证凭据（keychain profile 或 App Store Connect API key，二选一）"
    MISSING=1
  fi
  if [[ $MISSING -eq 0 ]]; then
    echo "==> 签名与公证的前置条件都齐了"
    exit 0
  fi
  echo "==> 前置条件不齐，上面标了 [缺] 的都补齐再来"
  exit 3
fi

IDENTITY="$(find_identity || true)"
if [[ -z "$IDENTITY" ]]; then
  echo "错误：本机没有 Developer ID Application 签名身份，无法做对外分发签名。" >&2
  echo "      本机现有的代码签名身份：" >&2
  security find-identity -v -p codesigning 2>/dev/null | sed 's/^/        /' >&2 || true
  echo "      拿到证书后（本机登录过 Xcode 账号，或导入 .p12）：" >&2
  echo "        export MUSELOOP_SIGN_IDENTITY='Developer ID Application: 名字 (TEAMID)'" >&2
  echo "      或让脚本自动找：删掉这行环境变量再跑一次。" >&2
  exit 3
fi
echo "==> 签名身份：$IDENTITY"

# ---------------------------------------------------------------- 签名
# 顺序：先签最里层（XPC 服务、Updater.app、daemon 可执行文件），再签 framework，
# 最后签 App 本体。App 打开的是 hardened runtime（公证要求）。
sign_nested() {
  local path="$1"
  codesign --force --sign "$IDENTITY" --options runtime --timestamp "$path"
}

sign_app_tree() {
  local app="$1"
  local framework="$app/Contents/Frameworks/Sparkle.framework"

  if [[ -d "$framework" ]]; then
    echo "==> 签 Sparkle 里的 XPC 服务与 Updater.app"
    # XPC 服务与 Updater.app 是独立 bundle，要单独签。
    while IFS= read -r item; do
      echo "    $item"
      sign_nested "$item"
    done < <(find "$framework" \( -name '*.xpc' -o -name 'Updater.app' \) -maxdepth 4 -type d | sort)
    echo "==> 签 Sparkle.framework"
    sign_nested "$framework"
  fi

  local bin_dir="$app/Contents/Resources/bin"
  if [[ -d "$bin_dir" ]]; then
    echo "==> 签 App 自带的 daemon 可执行文件"
    while IFS= read -r item; do
      echo "    $item"
      sign_nested "$item"
    done < <(find "$bin_dir" -maxdepth 1 -type f -perm +111 | sort)
  fi

  echo "==> 签 App 本体（hardened runtime + 时间戳）"
  codesign --force --sign "$IDENTITY" --options runtime --timestamp "$app"
}

if [[ -n "$APP_PATH" ]]; then
  [[ -d "$APP_PATH" ]] || { echo "错误：找不到 $APP_PATH" >&2; exit 2; }
  sign_app_tree "$APP_PATH"
  echo "==> 校验签名"
  codesign --verify --strict --deep "$APP_PATH"
  codesign -dv --verbose=2 "$APP_PATH" 2>&1 | sed 's/^/    /'
fi

if [[ "$SIGN_ONLY" == "1" ]]; then
  echo "==> 只签名，跳过公证（--sign-only）"
  exit 0
fi

# ---------------------------------------------------------------- 公证
# notarytool 只有装了完整 Xcode 才有；只有 Command Line Tools 时会明确报出来。
NOTARYTOOL="$(command -v notarytool || true)"
if [[ -z "$NOTARYTOOL" ]]; then
  NOTARYTOOL="$(xcrun --find notarytool 2>/dev/null || true)"
fi
if [[ -z "$NOTARYTOOL" ]]; then
  echo "错误：找不到 notarytool（公证工具）。" >&2
  echo "      它随完整 Xcode 提供；本机只有 Command Line Tools 时没有。" >&2
  echo "      xcode-select -p -> $(xcode-select -p 2>/dev/null || echo '未知')" >&2
  exit 4
fi
echo "==> notarytool：$NOTARYTOOL"

CREDENTIAL_ARGS=()
if [[ -n "${MUSELOOP_NOTARY_PROFILE:-}" ]]; then
  CREDENTIAL_ARGS=(--keychain-profile "$MUSELOOP_NOTARY_PROFILE")
  echo "==> 公证凭据：keychain profile '$MUSELOOP_NOTARY_PROFILE'"
elif [[ -n "${MUSELOOP_NOTARY_KEY:-}" && -n "${MUSELOOP_NOTARY_KEY_ID:-}" && -n "${MUSELOOP_NOTARY_ISSUER:-}" ]]; then
  CREDENTIAL_ARGS=(--key "$MUSELOOP_NOTARY_KEY" --key-id "$MUSELOOP_NOTARY_KEY_ID" --issuer "$MUSELOOP_NOTARY_ISSUER")
  echo "==> 公证凭据：App Store Connect API key（key-id=$MUSELOOP_NOTARY_KEY_ID）"
else
  echo "错误：没有公证凭据。" >&2
  echo "      两种给法：" >&2
  echo "        export MUSELOOP_NOTARY_PROFILE=museloop-notary" >&2
  echo "        # 先存一次：xcrun notarytool store-credentials museloop-notary --apple-id <apple id> --team-id <team id> --password <app 专用密码>" >&2
  echo "      或者：" >&2
  echo "        export MUSELOOP_NOTARY_KEY=/path/to/key.p8 MUSELOOP_NOTARY_KEY_ID=XXXX MUSELOOP_NOTARY_ISSUER=yyyy" >&2
  exit 4
fi

submit_and_wait() {
  local artifact="$1"
  echo "==> 公证提交：$artifact"
  "$NOTARYTOOL" submit "$artifact" "${CREDENTIAL_ARGS[@]}" --wait --timeout 30m
}

if [[ -n "$APP_PATH" ]]; then
  # notarytool 收 .app 时要打成 zip。
  WORK_ZIP="$(mktemp -d)/MuseLoop-notarize.zip"
  echo "==> 打包待公证的 zip"
  ditto -c -k --keepParent "$APP_PATH" "$WORK_ZIP"
  submit_and_wait "$WORK_ZIP"
  echo "==> 装订票据（staple）到 App"
  xcrun stapler staple "$APP_PATH"
  xcrun stapler validate "$APP_PATH"
  echo "==> 装订后重新签一次名（staple 会改包）"
  sign_app_tree "$APP_PATH"
fi

if [[ -n "$DMG_PATH" ]]; then
  submit_and_wait "$DMG_PATH"
  echo "==> 装订票据（staple）到 DMG"
  xcrun stapler staple "$DMG_PATH"
  xcrun stapler validate "$DMG_PATH"
fi

# ---------------------------------------------------------------- 分发校验
echo "==> Gatekeeper 校验"
if [[ -n "$APP_PATH" ]]; then
  spctl -a -t exec --verbose=4 "$APP_PATH" || {
    echo "错误：Gatekeeper 拒绝了这个 App（未公证或签名与公证票据不一致）" >&2
    exit 1
  }
fi
if [[ -n "$DMG_PATH" ]]; then
  spctl -a -t open --context context:primary-signature --verbose=4 "$DMG_PATH" || {
    echo "错误：Gatekeeper 拒绝了这个 DMG" >&2
    exit 1
  }
fi

echo "==> 签名、公证、装订都过了"
