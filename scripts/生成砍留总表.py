#!/usr/bin/env python3
"""生成 docs/砍留总表.md：上游 1184 条功能的逐条去向 + 规格表 185 条的去向。

数据来源（只读）：
  docs/功能清单-cao.md、docs/功能清单-loopx.md   上游原始清单
  docs/映射-上游ID-cao.md、docs/映射-上游ID-loopx.md  上游条目 → 处置
  docs/功能规格-P0.md                             规格定稿表 + 第 1 节砍除台账
  docs/规格-v1.md                                 分期路线（判断「主链路必需」）
"""

import re
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"

你点名保留 = {
    "P0-084", "P0-087", "P0-088", "P0-093", "P1-020", "P1-050", "P1-051",
    "P1-053", "P1-056", "P1-063", "P0-089", "P0-090", "P1-042",
}

砍类别说明 = {
    "集群与远程执行": "本机单机使用，多机协调、远程网关、冷源导入没有使用场景",
    "集群与远程": "同上",
    "决策平台与自动选模型": "选型交给模型自己判断和人工拍板，不做自动决策平台",
    "CAO 记忆系统": "全部砍掉：宿主 codex 自己已接 hindsight，museloop 不重复做写入、召回、注入、浏览",
    "LoopX 记忆实现": "同上，全砍",
    "tmux 终端后端": "终端统一走 herdr-core，不装 tmux，也不自建原生 PTY 代理",
    "herdr-app 后端": "用 hc 协议起终端 + 空间标签替代，功能上等效",
    "Agent Plugin 市场": "只保留事件插件机制与技能机制，不做插件市场",
    "CAO 全部界面": "界面全部自研并全中文，不抄上游前端",
    "LoopX 飞书/Lark 接入": "不接飞书，不做通道、收件箱、看板、捆绑扩展",
    "LoopX Workbench/Tauri 桌面/旧 Dashboard": "终端优先，不做桌面端与旧面板",
    "非 codex 的 provider": "只接 codex 一类宿主，Claude Code 与 pi 等有真实需求再接",
    "上游发布链路": "发布、打包、版本号自己管，不跟上游版本走",
}


def 读映射(路径):
    out = {}
    for 行 in Path(路径).read_text(encoding="utf-8").splitlines():
        if not 行.startswith("|") or "上游ID" in 行:
            continue
        c = [t.strip() for t in 行.strip("|").split("|")]
        if len(c) < 6:
            continue
        uid = c[0].strip("`")
        if not re.fullmatch(r"(CA|LX)-[A-Z]\d+", uid):
            continue
        out[uid] = {"处置": c[3], "对应": c[4], "依据": c[5], "名": c[1], "路径": c[2]}
    return out


def 读规格():
    留, 砍 = {}, {}
    for 行 in (DOCS / "功能规格-P0.md").read_text(encoding="utf-8").splitlines():
        if not re.match(r"^\| P[01]-\d+ \|", 行):
            continue
        c = [t.strip() for t in 行.strip("|").split("|")]
        条 = {"编号": c[0], "域": c[1], "说明": c[2], "来源": c[3],
              "上游": c[4], "借鉴": c[5], "规模": c[6], "验收": c[7]}
        (留 if c[8] == "留" else 砍)[c[0]] = 条
    return 留, 砍


def 读阶段():
    阶段 = {}
    当前 = None
    for 行 in (DOCS / "规格-v1.md").read_text(encoding="utf-8").splitlines():
        m = re.match(r"^### (阶段 \d+) · (.+)$", 行)
        if m:
            当前 = m.group(1)
            continue
        if 当前 and 行.startswith("覆盖："):
            编号们 = set(re.findall(r"P[01]-\d{3}", 行))
            for m2 in re.finditer(r"(P[01])-(\d{3})[~～-]+(?:(P[01])-)?(\d{3})", 行):
                p, a, p2, b = m2.groups()
                p2 = p2 or p
                if p == p2:
                    编号们 |= {f"{p}-{n:03d}" for n in range(int(a), int(b) + 1)}
            for n in 编号们:
                阶段[n] = 当前
    return 阶段


def 主():
    cao = 读映射(DOCS / "映射-上游ID-cao.md")
    lx = 读映射(DOCS / "映射-上游ID-loopx.md")
    映射 = {**cao, **lx}
    留, 砍 = 读规格()
    阶段 = 读阶段()

    出 = []
    w = 出.append
    w("# museloop · 上游功能砍留总表")
    w("")
    w("> 数据来源：两份上游全量清单（CAO 708 条、LoopX 476 条，共 1184 条）+ 两份追溯映射 + 本项目规格定稿表（185 条）。")
    w("> 生成脚本：`scripts/生成砍留总表.py`，上游清单或规格表变了重跑即可。")
    w("")

    处置 = Counter(v["处置"] for v in 映射.values())
    w("## 0. 总览")
    w("")
    w("| 口径 | 数量 |")
    w("|---|---|")
    w(f"| 上游功能条目总数 | {len(映射)}（CAO {len(cao)} + LoopX {len(lx)}） |")
    w(f"| 映射到规格条目（留） | {处置['留']} |")
    w(f"| 落在已砍边界内 | {处置['砍']} |")
    w(f"| 第 4 节待定（已逐条拍板） | {处置['待定']} |")
    w(f"| 上游零碎（未接） | {处置['未处置']} |")
    w(f"| **本项目规格条目** | **{len(留) + len(砍)} 条（留 {len(留)}、砍 {len(砍)}）** |")
    w("")

    # 第 1 节：砍
    w("## 1. 砍掉的")
    w("")
    w("### 1.1 十二类边界（按上游条目算，不是按规格条目）")
    w("")
    w("| 砍掉的类别 | 上游条数 | 为什么砍 |")
    w("|---|---|---|")
    类别 = defaultdict(list)
    for uid, v in 映射.items():
        if v["处置"] == "砍":
            类别[v["对应"]].append(uid)
    for 名, ids in sorted(类别.items(), key=lambda kv: -len(kv[1])):
        w(f"| {名} | {len(ids)} | {砍类别说明.get(名, '本机单用户用不上')} |")
    w("")
    w("### 1.2 本轮逐条拍板砍掉的规格条目")
    w("")
    w("| 编号 | 是什么 | 为什么砍 |")
    w("|---|---|---|")
    逐条理由 = {
        "P0-109": "第一版不做总开关，功能开关等稳定后再加",
        "P1-019": "只用 SQLite 一种存储，不做三种后端兼容层",
        "P1-024": "给记忆打分奖励属于「用反馈自动改写习惯」，与已砍的自学习同一类",
        "P1-027": "外部会话协作属于集群远程场景",
        "P1-029": "同上",
        "P1-039": "只在允许时间段才能改代码，单人本机用不上",
        "P1-044": "上游自带的一整套操作说明文档，我们自己写中文版",
        "P1-045": "上游自带的贡献指南那几篇，同上",
        "P1-064": "日常维护脚本与功能地图文档，自己项目自己管",
    }
    for 编号 in sorted(砍):
        w(f"| {编号} | {砍[编号]['说明']} | {逐条理由.get(编号, '')} |")
    w("")

    w("### 1.3 上游零碎（61 条，上游有、我们没接）")
    w("")
    w("多数是上游自己的边角能力，本机单用户用不上。")
    w("")
    w("| 上游ID | 是什么 | 判定 |")
    w("|---|---|---|")
    零碎 = [(uid, v) for uid, v in 映射.items() if v["处置"] == "未处置"]
    for uid, v in sorted(零碎):
        w(f"| {uid} | {v['名']} | {v['依据']} |")
    w("")

    w("### 1.4 第 4 节八条待定的落地")
    w("")
    w("| 编号 | 决定 | 涉及上游条目 |")
    w("|---|---|---|")
    待定 = defaultdict(list)
    for uid, v in 映射.items():
        if v["处置"] == "待定":
            待定[v["对应"]].append(uid)
    决定 = {
        "D-01": "砍（记忆体检）", "D-02": "只留安装 + 列表", "D-03": "砍（自学习）",
        "D-04": "砍（上游 MCP Apps / AG-UI / 插件创作说明）", "D-05": "只做本地令牌",
        "D-06": "砍（未结算回合恢复）", "D-07": "砍（深度研究与探索图谱）",
        "D-08": "砍（内容生产）",
    }
    for d in sorted(待定):
        ids = 待定[d]
        留着的 = [i for i in ids if i in ("CA-C13", "CA-C22")]
        说明 = 决定.get(d, "")
        if d == "D-02":
            说明 += f"（留 {len(留着的)} 条：列表与安装）"
        elif d == "D-05":
            说明 += "（上游的 OAuth / IdP / JWKS 三条全砍，令牌我们自己写）"
        else:
            说明 += f"（{len(ids)} 条全砍）"
        w(f"| {d} | {说明} | {len(ids)} 条 |")
    w("")

    # 第 2 节：留
    w("## 2. 留住的")
    w("")
    w("按域分组。每条标了它属于哪一类留：")
    w("")
    w("- **主链路必需**：没有它「派工 → AI 干活 → 收回结果 → 汇总 → 人工放行 → 证据可追」这条链就断了")
    w("- **你点名保留**：你明确说「这几条不砍」")
    w("- **增强 / 第二批**：主链路旁支，不做也不影响主线闭合")
    w("")
    主链路阶段 = {"阶段 0", "阶段 1", "阶段 2"}
    域序 = []
    for r in 留.values():
        if r["域"] not in 域序:
            域序.append(r["域"])
    for 域 in 域序:
        条目 = [r for r in 留.values() if r["域"] == 域]
        w(f"### {域}（{len(条目)} 条）")
        w("")
        w("| 编号 | 是什么 | 来源上游条目 | 批次 | 为什么留 |")
        w("|---|---|---|---|---|")
        for r in sorted(条目, key=lambda x: x["编号"]):
            批次 = "第一批" if r["编号"].startswith("P0") else "第二批"
            if r["编号"] in 你点名保留:
                理由 = "你点名保留"
            elif 阶段.get(r["编号"]) in 主链路阶段:
                理由 = "主链路必需"
            else:
                理由 = "增强 / 第二批"
            w(f"| {r['编号']} | {r['说明']} | {r['上游']} | {批次} | {理由} |")
        w("")

    # 第 3 节
    w("## 3. 为什么这么取舍")
    w("")
    w("一句话：**留能让你在本机把活派出去并验收的，砍只是别人仓库里才需要的。**")
    w("")
    w("| 判断 | 怎么砍的 |")
    w("|---|---|")
    w("| 要不要多机 | 集群、远程、冷源导入、跨节点调度全砍 —— 本机单用户没有使用场景 |")
    w("| 要不要多宿主 | 只接 Codex，其余 provider 全砍 —— 模型选型交给 codex 自己，museloop 不做模型路由，也不自建决策平台 |")
    w("| 要不要多套记忆 | CAO 与 LoopX 两套记忆实现全砍，宿主 codex 自己管 hindsight，museloop 不碰记忆 |")
    w("| 要不要多套界面 | 上游前端全砍，界面自己写、全中文，只留一套 Web，不做桌面端 |")
    w("| 要不要自己发版 | 发布、打包、版本号、Devcontainer 全砍，自己管 |")
    w("| 要不要装别人的东西 | 插件市场与发现机制砍掉，技能与插件机制本身留着 |")
    w("| 要不要另建终端层 | tmux 与原生 PTY 都砍，终端统一走 herdr-core |")
    w("| 要不要自己写文档 | 上游自带的手册与贡献指南砍掉，我们写中文版 |")
    w("")
    w(f"结果：上游 {len(映射)} 条里，真正接进本项目的是 {处置['留']} 条，收敛成规格表 {len(留)} 条功能；")
    w(f"其中第一批 {sum(1 for r in 留.values() if r['编号'].startswith('P0'))} 条是主链路，第二批 {sum(1 for r in 留.values() if r['编号'].startswith('P1'))} 条是旁支。")

    (DOCS / "砍留总表.md").write_text("\n".join(出) + "\n", encoding="utf-8")
    print(f"已生成 docs/砍留总表.md：上游 {len(映射)} 条，规格 {len(留) + len(砍)} 条")


if __name__ == "__main__":
    主()
