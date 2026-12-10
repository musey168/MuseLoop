#!/usr/bin/env python3
"""生成 docs/功能规格-P0-预填.md

规则：
1. 从两份上游清单读「裁剪建议」列（核心/部分/可选/可裁）。
2. 从两份映射表读 上游ID → 规格编号 的对应关系。
3. 每个规格条目按它关联的全部上游 ID 聚合保留强度，取最强：
   核心 > 部分 > 可选 > 可裁。只有全部落在「可裁」时才预填「砍」。
4. 待定条目按第 4 节已拍板决定落成留/砍。
5. 输出带「上游条目」与「预填」两列的新表，原表不动。
"""

import re
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"

STRENGTH = {"核心": 4, "部分": 3, "可选": 2, "可裁": 1}

# 第 4 节已拍板决定 → 待定上游条目怎么处理
D_裁决 = {
    "D-01": ("砍", "D-01 已定砍：记忆体检与脏数据清理不做"),
    "D-02": ("留", "D-02 已定：配置档只留安装与列表"),
    "D-03": ("砍", "D-03 已定砍：自学习不做"),
    "D-04": ("砍", "D-04 已定砍：上游 MCP Apps / AG-UI / 插件创作说明不做"),
    "D-05": ("留", "D-05 已定：鉴权只做本地令牌"),
    "D-06": ("砍", "D-06 已定砍：未结算回合恢复不做"),
    "D-07": ("砍", "D-07 已定砍：深度研究与探索图谱不做"),
    "D-08": ("砍", "D-08 已定砍：内容生产不做"),
}

# 人工收窄：D-02 决定落在哪些规格条目上
人工收窄 = {
    "P0-102": ("留", "D-02 已定：配置档只留安装与列表，本条是「安装」，保留"),
    "P1-025": ("留", "D-02 已定：配置档只留安装与列表，本条收窄为「只安装」，搜索砍掉"),
    "P1-061": ("留", "D-02 已定：配置档只留安装与列表，本条收窄为「只列表」，改与按模板生成砍掉"),
}

# 人工保底：上游自己标「可裁」，但你已拍板要的东西，不许被规则砍掉
人工保底 = {
    "P0-016": "你已拍板：终端后端只用 herdr-core，不做原生 PTY",
    "P0-019": "终端域基础能力，终端状态与输出缓冲要留着",
    "P0-112": "你已拍板：定时任务放第一批",
    "P1-023": "记忆统一走 hindsight 后端，这条是接口入口",
    "P1-062": "目录与偏好读写是基本配置能力",
}

# 你 2026-12-10 明确说「这几条不砍」的功能
你已拍板保留 = {
    "P0-084": "合并代码前自动跑检查，不通过就拦住合并",
    "P0-087": "让 AI 自动开 PR、排队做代码评审",
    "P0-088": "检查分支代码跟主线脱节了没有",
    "P1-050": "自动跑单元测试的 CI 流水线",
    "P1-051": "扫描依赖漏洞与密钥泄露",
    "P1-056": "CI 影响范围选择与分片",
    "P0-093": "用数学方法证明 AI 写的代码是对的",
    "P1-053": "多组对照基准测试",
    "P1-020": "跨项目汇总目标、待办与风险",
    "P1-063": "一键升级到上游最新版",
    "P0-089": "哨兵盯着进度跑偏，只记录不回写",
    "P0-090": "开工前提示还缺哪些能力",
    "P1-042": "自己的插件怎么注册、校验、卸载（第三方插件市场已砍，这部分自己写）",
    "P1-040": "一键断网开关留；上下文投递上限随截断能力一并保留",
    "P1-066": "你已拍板：流程方法内化，步骤可绑定技能文件路径",
    "P1-067": "你已拍板：flow 调度与并行分支保留",
    "P1-068": "你已拍板：内置流程模板与证据链回看保留",
    "P1-069": "你已拍板：继承宿主 codex 的配置与 hook，museloop 不接管记忆",
}

# 我推断与你已拍板那几条同属一条链、建议一起留的
建议同组保留 = {
    "P0-085": "跟「AI 自动开 PR + 评审」同一条链：公开问题到修复、验证、评审的闭环",
    "P0-086": "跟「AI 自动开 PR + 评审」同一条链：评审最终改动并授权一次安全修复",
    "P1-054": "跟「AI 自动开 PR + 评审」同一条链：校验说删掉的遗留代码真删了",
    "P1-052": "跟「CI 流水线」同一组：本地可靠性观测与性能诊断，不上传",
}

# 你 2026-12-10 明确说「砍掉」的
你已拍板砍掉 = {
    "P1-019": "你已定：只用 SQLite，三种存储后端兼容层砍掉",
    "P0-047": "你已定：记忆全砍，宿主 codex 自己管 hindsight",
    "P0-048": "你已定：记忆全砍，宿主 codex 自己管 hindsight",
    "P0-049": "你已定：记忆全砍，宿主 codex 自己管 hindsight",
    "P1-023": "你已定：记忆全砍，宿主 codex 自己管 hindsight",
    "P1-033": "你已定：记忆浏览页砍掉，用 hindsight 自己的界面",
    "P1-024": "你已定：给记忆打分奖励砍掉（属自学习）",
    "P1-027": "你已定：外部会话协作砍掉（集群远程）",
    "P1-029": "你已定：外部会话协作砍掉（集群远程）",
    "P1-039": "你已定：按时间段限制本地改动砍掉",
    "P1-044": "你已定：上游自带的一整套操作说明文档砍掉",
    "P1-045": "你已定：上游自带的贡献指南那几篇砍掉",
    "P1-064": "你已定：日常维护脚本与功能地图文档砍掉",
    "P0-109": "你已定：第一版不做总开关",
}

# 你已定但只保留其中一部分的条目
部分保留 = {
    "P1-018": "你已定：上下文超量截断留下（改了主意）",
}


def 读上游清单(path: Path, id前缀: str) -> dict:
    """返回 {上游ID: {名称, 路径, 裁剪建议}}，只取正文表首次出现。"""
    out = {}
    for 行 in path.read_text(encoding="utf-8").splitlines():
        if not 行.startswith("|"):
            continue
        cells = [c.strip() for c in 行.strip().strip("|").split("|")]
        if len(cells) < 10:
            continue
        m = re.fullmatch(rf"`?({id前缀}-[A-Z]\d+)`?", cells[0])
        if not m:
            continue
        uid = m.group(1)
        if uid in out:
            continue
        if cells[8] not in STRENGTH:
            continue
        out[uid] = {
            "名称": cells[2],
            "路径": cells[5],
            "裁剪建议": cells[8],
            "分类": cells[1],
        }
    return out


def 读映射表(path: Path) -> dict:
    """返回 {上游ID: (处置, 对应规格编号或砍类别, 判定依据)}。"""
    out = {}
    for 行 in path.read_text(encoding="utf-8").splitlines():
        if not 行.startswith("|") or "上游ID" in 行:
            continue
        cells = [c.strip() for c in 行.strip().strip("|").split("|")]
        if len(cells) < 6:
            continue
        uid = cells[0].strip("`")
        if not re.fullmatch(r"(CA|LX)-[A-Z]\d+", uid):
            continue
        out[uid] = (cells[3], cells[4], cells[5])
    return out


def 读规格表(path: Path) -> list:
    """读第 2、3 节的规格行。"""
    rows = []
    段 = None
    for 行 in path.read_text(encoding="utf-8").splitlines():
        if 行.startswith("## 2."):
            段 = "P0"
            continue
        if 行.startswith("## 3."):
            段 = "P1"
            continue
        if 行.startswith("## "):
            段 = None
            continue
        if 段 is None or not 行.startswith("| P"):
            continue
        cells = [c.strip() for c in 行.strip().strip("|").split("|")]
        # 8 列 = 合并前的旧表；9 列 = 含「上游条目」列
        if len(cells) == 8:
            cells = cells[:4] + ["—"] + cells[4:]
        elif len(cells) != 9:
            print(f"⚠ 列数不是 9，已跳过：{行[:40]}")
            continue
        rows.append({"批次": 段, "编号": cells[0], "域": cells[1], "说明": cells[2],
                     "来源": cells[3], "借鉴": cells[5], "规模": cells[6],
                     "验收": cells[7], "选择": cells[8]})
    return rows


def main():
    cao = 读上游清单(DOCS / "功能清单-cao.md", "CA")
    lx = 读上游清单(DOCS / "功能清单-loopx.md", "LX")
    清单 = {**cao, **lx}
    映射 = {**读映射表(DOCS / "映射-上游ID-cao.md"), **读映射表(DOCS / "映射-上游ID-loopx.md")}
    规格 = 读规格表(DOCS / "功能规格-P0.md")

    # 规格编号 → 上游 ID 列表
    归属 = defaultdict(list)
    待定组 = defaultdict(list)
    未处置 = []
    砍类别 = defaultdict(list)
    for uid, (处置, 对应, 依据) in 映射.items():
        if 处置 == "留":
            编号们 = [n.strip() for n in re.split(r"[、,，]", 对应)]
            命中 = [n for n in 编号们 if re.fullmatch(r"(P0-\d{3}|P1-\d{3})", n)]
            if 命中:
                for n in 命中:
                    归属[n].append(uid)
                continue
            未处置.append((uid, 处置, 对应, 依据))
        elif 处置 == "待定":
            d = re.fullmatch(r"D-0\d", 对应)
            if d:
                待定组[d.group(0)].append(uid)
            else:
                未处置.append((uid, 处置, 对应, 依据))
        elif 处置 == "砍":
            砍类别[对应].append(uid)
        else:
            未处置.append((uid, 处置, 对应, 依据))

    def 聚合(ids):
        计数 = defaultdict(int)
        for uid in ids:
            计数[清单[uid]["裁剪建议"]] += 1
        if not 计数:
            return None, {}
        最强 = max(计数, key=lambda k: STRENGTH[k])
        return 最强, dict(计数)

    out_lines = []
    统计 = defaultdict(int)
    for row in 规格:
        ids = 归属.get(row["编号"], [])
        最强, 计数 = 聚合(ids)
        if 最强 is None:
            预填 = "留"
            理由 = "自研条目，无上游来源"
            标记 = ""
        else:
            预填 = "留" if STRENGTH[最强] >= STRENGTH["可选"] else "砍"
            明细 = "、".join(f"{k}{v}" for k, v in sorted(计数.items(), key=lambda kv: -STRENGTH[kv[0]]))
            理由 = f"上游 {len(ids)} 条（{明细}）→ {预填}"
            标记 = "待复核" if "可选" in 计数 and STRENGTH[最强] >= STRENGTH["可选"] else ""
        if row["编号"] in 人工收窄:
            预填, 理由 = 人工收窄[row["编号"]]
            标记 = ""
        if row["编号"] in 人工保底:
            预填 = "留"
            理由 = f"人工保底：{人工保底[row['编号']]}（上游标可裁也不砍）"
            标记 = ""
        if row["编号"] in 你已拍板保留:
            预填 = "留"
            理由 = f"**你已拍板保留**：{你已拍板保留[row['编号']]}"
            标记 = ""
        elif row["编号"] in 你已拍板砍掉:
            预填 = "砍"
            理由 = f"**你已拍板砍掉**：{你已拍板砍掉[row['编号']]}"
            标记 = ""
        elif row["编号"] in 部分保留:
            预填 = "留"
            理由 = f"**你已拍板部分保留**：{部分保留[row['编号']]}"
            标记 = ""
        elif row["编号"] in 建议同组保留:
            预填 = "留"
            理由 = f"建议同组保留：{建议同组保留[row['编号']]}"
            标记 = "待复核"
        elif 预填 == "砍":
            标记 = "待复核"
        统计[f"{row['批次']}-{预填}"] += 1
        if 标记:
            统计["待复核"] += 1
        out_lines.append(
            f"| {row['编号']} | {row['域']} | {row['说明']} | {row['来源']} | "
            f"{'、'.join(ids) if ids else '—'} | {row['借鉴']} | {row['规模']} | {row['验收']} | "
            f"**{预填}** | {理由}{'｜' + 标记 if 标记 else ''} |"
        )

    doc = []
    doc.append("# museloop 功能规格 · P0 / P1 预填复核表")
    doc.append("")
    doc.append("> 本表由 `scripts/生成预填表.py` 从「上游清单的裁剪建议列」自动预填，**不是我的决定**。")
    doc.append("> 你只需要把不对的行改掉；改完的表就是最终规格。")
    doc.append("")
    doc.append("## 0. 预填规则")
    doc.append("")
    doc.append("| 上游裁剪建议 | 含义（上游调研员的判断） | 预填动作 |")
    doc.append("|---|---|---|")
    doc.append("| 核心 | 不做这条整个上游就残废 | 留 |")
    doc.append("| 部分 | 只覆盖了上游的一部分 | 留 |")
    doc.append("| 可选 | 有用但可以不要 | 留，并标「待复核」 |")
    doc.append("| 可裁 | 上游自己也建议砍 | 砍 |")
    doc.append("")
    doc.append("- 一个规格条目对应多条上游时，**取最强的那条**（核心 > 部分 > 可选 > 可裁）；只有全部上游都标「可裁」才预填砍。")
    doc.append("- 第 4 节 D-01~D-08 已拍板的，按决定落值。")
    doc.append("- 自研条目（无上游来源）默认留。")
    doc.append("- 5 条**人工保底**条目（终端后端、终端状态、定时任务、记忆后端接口、目录偏好）你已拍板要，不按上游「可裁」砍，标了「人工保底」。")
    doc.append("- 预填为「砍」的条目一律标「待复核」，你重点看这部分。")
    doc.append("")
    doc.append("## 1. 第一批 P0（预填）")
    doc.append("")
    doc.append("| 编号 | 域 | 白话说明 | 来源 | 上游条目 | 借鉴自(上游:行) | 规模 | 验收方式 | 预填 | 理由 |")
    doc.append("|---|---|---|---|---|---|---|---|---|---|")
    doc.extend(l for l in out_lines if l.startswith("| P0-"))
    doc.append("")
    doc.append("## 2. 第二批 P1（预填）")
    doc.append("")
    doc.append("| 编号 | 域 | 白话说明 | 来源 | 上游条目 | 借鉴自(上游:行) | 规模 | 验收方式 | 预填 | 理由 |")
    doc.append("|---|---|---|---|---|---|---|---|---|---|")
    doc.extend(l for l in out_lines if l.startswith("| P1-"))
    doc.append("")
    doc.append("## 3. 统计")
    doc.append("")
    doc.append("| 批次 | 预填留 | 预填砍 | 小计 |")
    doc.append("|---|---|---|---|")
    for b in ("P0", "P1"):
        留 = 统计[f"{b}-留"]
        砍 = 统计[f"{b}-砍"]
        doc.append(f"| {b} | {留} | {砍} | {留 + 砍} |")
    doc.append("")
    doc.append(f"其中标了「待复核」的：**{统计['待复核']} 条**（上游标「可选」，我按规则留了，你复核一下）。")
    doc.append("")
    doc.append("上游 1184 条功能条目的去向：")
    doc.append("")
    doc.append("| 去向 | 条数 |")
    doc.append("|---|---|")
    doc.append(f"| 落到 P0/P1 规格条目（留） | {len({u for v in 归属.values() for u in v})} |")
    doc.append(f"| 落在已砍类别 | {sum(len(v) for v in 砍类别.values())} |")
    doc.append(f"| 待定（D-01~D-08，已拍板） | {sum(len(v) for v in 待定组.values())} |")
    doc.append(f"| 未处置（见第 5 节，需你定） | {len(未处置)} |")
    doc.append("")
    doc.append("## 4. 第 4 节已拍板条目的落地（上游待定条目）")
    doc.append("")
    doc.append("| 决定 | 上游条目 | 名称 | 裁剪建议 | 落地 |")
    doc.append("|---|---|---|---|---|")
    for d in sorted(待定组):
        决定, 说明 = D_裁决[d]
        for uid in sorted(待定组[d]):
            # D-02 只留「安装」与「列表」两条，其余配置档接口砍掉
            if d == "D-02":
                留名单 = {"CA-C13", "CA-C22"}
                落地 = "**留**（安装 / 列表）" if uid in 留名单 else "砍"
                if uid in 留名单:
                    说明 = "D-02 已定：配置档只留安装与列表"
                else:
                    说明 = "D-02 已定：配置档只留安装与列表，本条属于其余部分"
            else:
                落地 = f"**{决定}**"
            info = 清单.get(uid, {})
            doc.append(
                f"| {d} | {uid} | {info.get('名称', '—')} | {info.get('裁剪建议', '—')} | {落地}（{说明}） |"
            )
    doc.append("")
    doc.append("## 5. 上游有、我们没接的单项（未处置）")
    doc.append("")
    doc.append(f"合计 **{len(未处置)} 条**上游功能没有落到任何规格条目上，多数是上游的边角或已被砍类别覆盖。")
    doc.append("")
    doc.append("| 上游ID | 名称 | 分类 | 裁剪建议 | 映射表判定 | 说明 | 建议 |")
    doc.append("|---|---|---|---|---|---|---|")
    for uid, 处置, 对应, 依据 in sorted(未处置):
        info = 清单.get(uid, {})
        建议 = "砍" if info.get("裁剪建议") == "可裁" else "留（需你定）"
        doc.append(
            f"| {uid} | {info.get('名称', '—')} | {info.get('分类', '—')} | "
            f"{info.get('裁剪建议', '—')} | {处置}：{对应} | {依据} | **{建议}** |"
        )
    doc.append("")
    (DOCS / "功能规格-P0-预填.md").write_text("\n".join(doc), encoding="utf-8")
    print(f"已生成 docs/功能规格-P0-预填.md：{len(out_lines)} 条规格条目，{len(未处置)} 条未处置上游条目")
    print(dict(统计))


if __name__ == "__main__":
    main()
