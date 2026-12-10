#!/usr/bin/env python3
"""把 30 张票发布成 GitHub Issues（to-tickets 第 5 步）

- 按依赖顺序发布（阻塞者先建），每张票挂成父 issue #1 的子 issue
- 用 GitHub 原生阻塞关系（--blocked-by），所以票面里不写「阻塞关系」段
- 全部打 ready-for-agent 标签
- 父 issue 不关闭、不修改
"""

import importlib.util
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

spec = importlib.util.spec_from_file_location("起草票据", ROOT / "scripts" / "起草票据.py")
起草 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(起草)

父号 = 1
票目录 = Path("/tmp/tickets")
票目录.mkdir(exist_ok=True)


def 读规格():
    表 = {}
    for 行 in (ROOT / "docs" / "功能规格-P0.md").read_text(encoding="utf-8").splitlines():
        if not re.match(r"^\| P[01]-\d+ \|", 行):
            continue
        c = [t.strip() for t in 行.strip("|").split("|")]
        表[c[0]] = {"说明": c[2], "验收": c[7]}
    return 表


def 建票面(规, 交付, 规格, 文件域=None):
    条 = ["## 父任务", "", "museloop：本地优先的 Agent 控制面（项目规格）—— #1", "",
          "## 要做什么", "", 交付, "", "## 覆盖的规格条目", ""]
    for s in 规:
        条.append(f"- {s}：{规格[s]['说明']}")
    条 += ["", "## 验收标准", ""]
    for s in 规:
        条.append(f"- [ ] {s}：{规格[s]['验收']}")
    条.append(f"- [ ] 这一票单独就能演示：{交付}")
    if 文件域:
        条 += ["", "## 文件域", "",
               "这张票独占这些文件或目录，别碰别人的。改到别人的文件域要等那张票落定。", ""]
        for p in 文件域:
            条.append(f"- `{p}`")
    return "\n".join(条) + "\n"


def gh(args, 重试=3):
    for i in range(重试):
        r = subprocess.run(["gh"] + args, capture_output=True, text=True)
        if r.returncode == 0:
            return r.stdout.strip()
        if i == 重试 - 1:
            raise SystemExit(f"gh {' '.join(args[:3])} 失败：{r.stderr.strip()}")
        time.sleep(2)


def 找已有票(标题):
    """按标题找已发布的票号，找不到返回 None。

    没有这层保护，脚本跑第二遍就会把 31 张票全部重发一遍。
    """
    out = gh(["issue", "list", "--state", "all", "--limit", "200",
              "--json", "number,title", "--jq", f'.[] | select(.title == "{标题}") | .number'])
    行 = [x for x in out.splitlines() if x.strip()]
    return int(行[0]) if 行 else None


def main():
    规格 = 读规格()
    号表 = {}
    for 编号, 标题, 阻塞, 规, 交付 in 起草.票:
        if 编号 in 号表:
            continue
        已有 = 找已有票(f"{编号}：{标题}")
        if 已有:
            号表[编号] = 已有
            print(f"{编号} → #{已有} {标题}（已存在，跳过新建）")
            continue
        body = 建票面(规, 交付, 规格, 起草.文件域.get(编号))
        路径 = 票目录 / f"{编号}.md"
        路径.write_text(body, encoding="utf-8")
        args = ["issue", "create",
                "--title", f"{编号}：{标题}",
                "--body-file", str(路径),
                "--parent", str(父号),
                "--label", "ready-for-agent"]
        阻塞号 = [号表[b] for b in 阻塞]
        if 阻塞号:
            args += ["--blocked-by", ",".join(str(n) for n in 阻塞号)]
        out = gh(args)
        新号 = int(out.rstrip("/").split("/")[-1])
        号表[编号] = 新号
        print(f"{编号} → #{新号} {标题}" + (f"（被 {阻塞} 挡住）" if 阻塞 else "（可立即开工）"))
        time.sleep(0.4)

    print("\n映射：")
    for k, v in 号表.items():
        print(f"  {k} = #{v}")
    (票目录 / "映射.txt").write_text(
        "\n".join(f"{k}=#{v}" for k, v in 号表.items()), encoding="utf-8")


if __name__ == "__main__":
    main()
