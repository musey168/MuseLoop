#!/usr/bin/env bash
# 文档清单（铁律 B3 的强制方式）：登记每份文档的字节大小与分类。
# 分类规则：复述代码 → 删；可机制强制 → 转检查器后删文字；判断性 → 简洁留。
set -euo pipefail

cd "$(dirname "$0")/.."

printf '%-8s %-10s %-8s %s\n' "字节" "分类" "被引用" "文件"
printf '%s\n' "--------------------------------------------------------"

total=0
while IFS= read -r file; do
  [ -n "$file" ] || continue
  file="${file#./}"
  size=$(wc -c <"$file" | tr -d ' ')
  total=$((total + size))

  case "$file" in
    docs/adr/*) kind="决策" ;;
    docs/agents/*) kind="技能配置" ;;
    docs/规格-*.md | docs/功能规格.md) kind="规格" ;;
    docs/功能选型.md) kind="台账" ;;
    README*.md | AGENTS.md | GLOSSARY.md) kind="说明" ;;
    *) kind="其它" ;;
  esac

  base=$(basename "$file")
  refs=$( { grep -rlF "$base" --include="*.md" . 2>/dev/null | grep -v "^\./$file$" || true; } | wc -l | tr -d ' ')
  [ "$refs" -gt 0 ] && cited="是($refs)" || cited="否"

  printf '%-8s %-10s %-8s %s\n' "$size" "$kind" "$cited" "$file"
done < <(find . -name '*.md' -not -path './.git/*' -print0 | xargs -0 -n1 printf '%s\n')

printf '%s\n' "--------------------------------------------------------"
printf '合计 %s 字节\n' "$total"
