#!/usr/bin/env python3
"""把改过的规格同步到已发布的 GitHub 票面（不改标题、不改阻塞关系）

为什么要单独一个脚本：`发布票据.py` 只会新建 issue。改了 `docs/功能规格-P0.md`
的「验收方式」列之后，票面不会自动跟着变，被派出去的 agent 照着旧票面实现就会跑偏。
这个脚本按 `docs/票据-与-Issue对照.md` 的对照关系，把票面重算一遍并更新到 GitHub。

用法：
    python3 scripts/同步票面.py           # 同步全部票
    python3 scripts/同步票面.py T03 T04   # 只同步指定票
    python3 scripts/同步票面.py --dry     # 只比对，不写
"""

import importlib.util
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

spec = importlib.util.spec_from_file_location("起草票据", ROOT / "scripts" / "起草票据.py")
起草 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(起草)

发布 = importlib.util.spec_from_file_location("发布票据", ROOT / "scripts" / "发布票据.py")
发 = importlib.util.module_from_spec(发布)
发布.loader.exec_module(发)

对照 = ROOT / "docs" / "票据-与-Issue对照.md"


def 读对照():
    """从对照表读出 票号 → issue 号。"""
    表 = {}
    for 行 in 对照.read_text(encoding="utf-8").splitlines():
        c = [t.strip() for t in 行.strip("|").split("|")]
        if len(c) >= 2 and c[0].startswith("T") and c[0][1:].isdigit():
            表[c[0]] = int(c[1].lstrip("#"))
    return 表


def gh(args, 重试=3):
    for i in range(重试):
        r = subprocess.run(["gh"] + args, capture_output=True, text=True)
        if r.returncode == 0:
            return r.stdout.strip()
        if i == 重试 - 1:
            raise SystemExit(f"gh {' '.join(args[:3])} 失败：{r.stderr.strip()}")
        time.sleep(2)


def main():
    参数 = sys.argv[1:]
    只看 = 参数 == ["--dry"]
    指定 = [a for a in 参数 if a.startswith("T") and a[1:].isdigit()]

    规格 = 发.读规格()
    号表 = 读对照()
    改了几张 = 0

    for 编号, 标题, 阻塞, 规, 交付 in 起草.票:
        if 指定 and 编号 not in 指定:
            continue
        if 编号 not in 号表:
            print(f"跳过 {编号}：对照表里没有它的 issue 号")
            continue
        号 = 号表[编号]
        新面 = 发.建票面(规, 交付, 规格, 起草.文件域.get(编号))
        旧面 = gh(["issue", "view", str(号), "--json", "body", "--jq", ".body"])
        if 旧面.strip() == 新面.strip():
            continue
        改了几张 += 1
        if 只看:
            print(f"{编号} (#{号}) 有差异")
            continue
        路径 = Path(f"/tmp/tickets/sync-{编号}.md")
        路径.parent.mkdir(exist_ok=True)
        路径.write_text(新面, encoding="utf-8")
        gh(["issue", "edit", str(号), "--body-file", str(路径)])
        print(f"{编号} (#{号}) 已更新")
        time.sleep(0.4)

    print(f"\n{改了几张} 张票有差异" + ("（--dry，未写入）" if 只看 else "（已写入）"))


if __name__ == "__main__":
    main()
