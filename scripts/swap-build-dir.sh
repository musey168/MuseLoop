#!/usr/bin/env bash
# 把构建产物目录换到另一个位置，并清掉 ModuleCache。
#
# 为什么必须清 ModuleCache：pcm（预编译模块）里写死了构建时的绝对路径。
# 目录一换，旧 pcm 指向的路径就不存在了，接下来编译会以
# 「pcm 指向的模块找不到」失败 —— 这就是挪过 .build 之后编译不过的原因。
#
# 用法：scripts/swap-build-dir.sh <新的构建目录> <目标 .build 目录>
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "用法：scripts/swap-build-dir.sh <新的构建目录> <目标 .build 目录>" >&2
  exit 2
fi

NEW_DIR="$1"
TARGET_DIR="$2"

if [[ ! -d "$NEW_DIR" ]]; then
  echo "新目录不存在：$NEW_DIR" >&2
  exit 2
fi

# 旧的先挪到一边，再把新的换上去（挪完再删：删不掉也不影响新的目录）。
OLD_DIR="${TARGET_DIR}.old-$$"
if [[ -e "$TARGET_DIR" ]]; then
  mv "${TARGET_DIR}" "$OLD_DIR"
fi
mv "$NEW_DIR" "${TARGET_DIR}"

# 清掉 ModuleCache：pcm 里写死了旧路径，留着就会让编译失败。
if [[ -d "${TARGET_DIR}" ]]; then
  find "${TARGET_DIR}" -depth -path "*/ModuleCache/*" -delete
  find "${TARGET_DIR}" -depth -type d -name ModuleCache -delete
fi

if [[ -e "$OLD_DIR" ]]; then
  find "$OLD_DIR" -depth -delete
fi

echo "已把 $NEW_DIR 换到 ${TARGET_DIR}，并清掉 ModuleCache"
