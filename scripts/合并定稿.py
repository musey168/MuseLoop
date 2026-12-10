#!/usr/bin/env python3
"""把预填表的定稿结果合并回 docs/功能规格-P0.md

第 2、3 节表格加一列「上游条目」（原始上游 ID），「你的选择」列写成留/砍。
"""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
主表 = ROOT / "docs" / "功能规格-P0.md"
预填 = ROOT / "docs" / "功能规格-P0-预填.md"

# 拍板后白话说明要改的条目
说明改写 = {
    "P1-040": "上下文投递上限与一键断网开关：超上限截断，断网时禁止一切对外请求",
    "P1-025": "安装现成配置档（只安装，不做搜索）",
    "P1-061": "列配置档（只能列表，不能改、不能按模板生成）",
    "P0-079": "让编程助手按需读一份技能说明：技能来源是本机目录，museloop 只登记路径与开关，不托管正文",
    "P1-035": "技能与提示词页：只管技能路径与启停开关，不做正文编辑器",
}


def 读预填():
    rows = {}
    for 行 in 预填.read_text(encoding="utf-8").splitlines():
        if not re.match(r"^\| P[01]-\d+ \|", 行):
            continue
        c = [t.strip() for t in 行.strip("|").split("|")]
        rows[c[0]] = {
            "编号": c[0], "域": c[1], "说明": c[2], "来源": c[3], "上游": c[4],
            "借鉴": c[5], "规模": c[6], "验收": c[7],
            "选择": "砍" if c[8] == "**砍**" else "留",
        }
    return rows


def main():
    rows = 读预填()
    assert len(rows) == 185, f"预填表条目数不对：{len(rows)}"

    out = []
    段 = None
    for 行 in 主表.read_text(encoding="utf-8").splitlines():
        if 行.startswith("## 2."):
            段 = "P0"
            out.append(行)
            continue
        if 行.startswith("## 3."):
            段 = "P1"
            out.append(行)
            continue
        if 行.startswith("## "):
            段 = None
            out.append(行)
            continue
        if 段 and re.match(r"^\| P[01]-\d+ \|", 行):
            r = rows[行.split("|")[1].strip()]
            说明 = 说明改写.get(r["编号"], r["说明"])
            out.append(
                f"| {r['编号']} | {r['域']} | {说明} | {r['来源']} | {r['上游']} | "
                f"{r['借鉴']} | {r['规模']} | {r['验收']} | {r['选择']} |"
            )
            continue
        if 段 and 行.startswith("| 编号 |"):
            out.append("| 编号 | 域 | 白话说明 | 来源 | 上游条目 | 借鉴自(上游:行) | 规模 | 验收方式 | 你的选择 |")
            out.append("|---|---|---|---|---|---|---|---|---|")
            continue
        if 段 and 行.startswith("|---"):
            continue  # 旧的分隔行，列数已变，跳过
        if 段 and 行 == "" and out and out[-1].startswith("|---"):
            continue  # 表头后的空行
        out.append(行)

    主表.write_text("\n".join(out) + "\n", encoding="utf-8")
    留 = sum(1 for r in rows.values() if r["选择"] == "留")
    print(f"已合并：185 条，留 {留}，砍 {185 - 留}")


if __name__ == "__main__":
    main()
