#!/usr/bin/env bash
# 分发级校验（票 #82）：签名、公证、DMG、布局、溯源、自动更新配置，逐条真跑。
#
# 用法：
#   scripts/verify-distribution.sh --app .build/package/MuseLoop.app [--dmg .build/package/MuseLoop-0.1.0.dmg]
#
# 任何一条不过就退出码 1，并在最后打印哪几条没过。
# 没验的项直接说没验，不含糊过去。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH=""
DMG_PATH=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app) APP_PATH="$2"; shift 2 ;;
    --dmg) DMG_PATH="$2"; shift 2 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done
if [[ -z "$APP_PATH" ]]; then
  echo "用法：scripts/verify-distribution.sh --app <MuseLoop.app> [--dmg <file.dmg>]" >&2
  exit 2
fi

FAILED=()

pass() { echo "[通过] $1"; }
fail() { echo "[不通过] $1"; FAILED+=("$1"); }

# ---------------------------------------------------------------- 签名
echo "==> codesign --verify --strict --deep"
if OUT="$(codesign --verify --strict --deep --verbose=2 "$APP_PATH" 2>&1)"; then
  pass "codesign --verify --strict --deep"
  [[ -n "$OUT" ]] && echo "    $OUT"
else
  fail "codesign --verify --strict --deep：$OUT"
fi

echo "==> 签名身份"
SIGINFO="$(codesign -dv --verbose=4 "$APP_PATH" 2>&1)"
echo "$SIGINFO" | sed 's/^/    /'
if echo "$SIGINFO" | grep -q 'Authority=Developer ID Application'; then
  pass "Developer ID 签名"
else
  fail "不是 Developer ID 签名（对外分发需要 Developer ID Application）"
fi

# ---------------------------------------------------------------- Gatekeeper
echo "==> spctl -a -t exec --verbose=4"
if OUT="$(spctl -a -t exec --verbose=4 "$APP_PATH" 2>&1)"; then
  if echo "$OUT" | grep -q 'override=security disabled'; then
    # 本机把 Gatekeeper 关掉了，这种通过不算数：要真在开着 Gatekeeper 的机器上再跑一次。
    echo "[注意] 本机 Gatekeeper 是关着的（override=security disabled），这次 spctl 通过不算数"
    echo "$OUT" | sed 's/^/    /'
    fail "Gatekeeper 本机被禁用，没法验"
  else
    pass "Gatekeeper 接受这个 App"
    echo "$OUT" | sed 's/^/    /'
  fi
else
  fail "Gatekeeper 拒绝：$OUT"
fi

# ---------------------------------------------------------------- 公证票据
echo "==> stapler validate"
if xcrun --find stapler >/dev/null 2>&1; then
  if OUT="$(xcrun stapler validate "$APP_PATH" 2>&1)"; then
    pass "公证票据已装订（stapled）"
    echo "$OUT" | sed 's/^/    /'
  else
    fail "没有装订公证票据：$OUT"
  fi
else
  echo "[跳过] 本机没有 stapler（需要完整 Xcode），没验公证票据"
fi

# ---------------------------------------------------------------- 溯源
echo "==> 溯源信息（commit / 构建时间）"
COMMIT="$(/usr/libexec/PlistBuddy -c 'Print :MUSELOOPGitCommit' "$APP_PATH/Contents/Info.plist" 2>/dev/null || true)"
BUILDTIME="$(/usr/libexec/PlistBuddy -c 'Print :MUSELOOPBuildTime' "$APP_PATH/Contents/Info.plist" 2>/dev/null || true)"
if [[ "$COMMIT" =~ ^[0-9a-f]{40}$ ]]; then
  pass "Info.plist 里的 commit：$COMMIT"
else
  fail "Info.plist 里没有合法的 commit（读到：${COMMIT:-空}）"
fi
if [[ -n "$BUILDTIME" ]]; then
  pass "Info.plist 里的构建时间：$BUILDTIME"
else
  fail "Info.plist 里没有构建时间"
fi

echo "==> App --version 自报溯源"
VERSION_OUT="$("$APP_PATH/Contents/MacOS/MuseLoop" --version 2>&1)"
echo "$VERSION_OUT" | sed 's/^/    /'
if echo "$VERSION_OUT" | grep -q "$COMMIT"; then
  pass "--version 里的 commit 与 Info.plist 一致"
else
  fail "--version 里的 commit 与 Info.plist 不一致"
fi

# ---------------------------------------------------------------- 自动更新
echo "==> 自动更新（Sparkle 2）"
if [[ -d "$APP_PATH/Contents/Frameworks/Sparkle.framework" ]]; then
  pass "Sparkle.framework 已嵌进 App"
else
  fail "App 里没有 Sparkle.framework"
fi
if OUT="$("$APP_PATH/Contents/MacOS/MuseLoop" --updater-check 2>&1)"; then
  echo "$OUT" | sed 's/^/    /'
  pass "--updater-check 能跑"
else
  fail "--updater-check 跑不起来：$OUT"
fi
FEED="$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$APP_PATH/Contents/Info.plist" 2>/dev/null || true)"
PUBKEY="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$APP_PATH/Contents/Info.plist" 2>/dev/null || true)"
if [[ -n "$FEED" ]]; then
  pass "SUFeedURL：$FEED"
else
  echo "[没配] SUFeedURL：没写（打包时给 MUSELOOP_APPCAST_URL 才写），所以这个包不会自动检查更新"
fi
if [[ -n "$PUBKEY" ]]; then
  pass "SUPublicEDKey 已写入"
else
  fail "Info.plist 里没有 SUPublicEDKey（Sparkle 2 校验更新包靠它）"
fi

# ---------------------------------------------------------------- DMG
if [[ -n "$DMG_PATH" ]]; then
  echo "==> hdiutil verify"
  if OUT="$(hdiutil verify "$DMG_PATH" 2>&1)"; then
    pass "hdiutil verify"
    echo "$OUT" | tail -3 | sed 's/^/    /'
  else
    fail "hdiutil verify：$OUT"
  fi

  echo "==> DMG 布局校验"
  if OUT="$(node "$ROOT/scripts/check-dmg-layout.mjs" "$DMG_PATH" 2>&1)"; then
    pass "check-dmg-layout.mjs"
    echo "$OUT" | sed 's/^/    /'
  else
    fail "check-dmg-layout.mjs：$OUT"
  fi

  echo "==> 挂载后逐个校验签名"
  MOUNT="$(mktemp -d /tmp/museloop-verify.XXXXXX)"
  if hdiutil attach "$DMG_PATH" -nobrowse -readonly -mountpoint "$MOUNT" >/dev/null 2>&1; then
    if OUT="$(codesign --verify --strict --deep --verbose=2 "$MOUNT/MuseLoop.app" 2>&1)"; then
      pass "DMG 里的 App 签名有效"
    else
      fail "DMG 里的 App 签名无效：$OUT"
    fi
    if OUT="$(spctl -a -t exec --verbose=4 "$MOUNT/MuseLoop.app" 2>&1)"; then
      if echo "$OUT" | grep -q 'override=security disabled'; then
        echo "[注意] DMG 里的 App：spctl 通过是因为本机关了 Gatekeeper，不算数"
        fail "DMG 里的 App：Gatekeeper 本机被禁用，没法验"
      else
        pass "DMG 里的 App 过 Gatekeeper"
      fi
    else
      fail "DMG 里的 App 过不了 Gatekeeper：$OUT"
    fi
    hdiutil detach "$MOUNT" -quiet >/dev/null 2>&1 || true
    rmdir "$MOUNT" 2>/dev/null || true
  else
    fail "挂载 DMG 失败"
  fi
else
  echo "[没验] 没给 --dmg，DMG 相关的没验"
fi

echo
echo "==> 结果"
if [[ ${#FAILED[@]} -eq 0 ]]; then
  echo "全部通过"
  exit 0
fi
echo "没过 ${#FAILED[@]} 条："
for item in "${FAILED[@]}"; do
  echo "  - $item"
done
exit 1
