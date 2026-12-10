#!/usr/bin/env python3
"""起草 museloop 的纵向切片票据（to-tickets 第 3 步）

票 = tracer bullet：一条能独立演示的端到端行为，标出阻塞它的票。
验收标准直接取自规格表的「验收方式」列，不另编。
"""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

票 = [
    ("T01", "验收骨架与功能注册表", [], ["P0-095", "P0-096", "P0-097", "P0-098", "P0-082", "P0-091"],
     "一条功能登记成一项，跑它的验收命令能出结论，跑完全部能出总表"),
    ("T02", "状态库、事件流与迁移器", [], ["P0-033", "P0-034", "P0-036", "P0-044"],
     "所有状态变化落进一个 SQLite 库并按顺序追加成事件流，旧目录启动自动升级"),
    ("T03", "状态目录、配置与初始化", [], ["P0-035", "P0-100", "P0-101", "P0-102", "P0-103", "P0-104", "P0-105", "P0-108", "P0-110", "P1-060", "P1-061", "P1-062"],
     "一条命令初始化出规范的目录布局与配置，改完配置重启仍生效，能装现成配置档、能列出、能管交给编程助手的环境变量"),
    ("T04", "命令行骨架与帮助", ["T03"], ["P0-065", "P0-066", "P0-099", "P0-111"],
     "命令行有统一入口、全局选项、中文帮助与版本号，一条命令能起本地开发环境"),
    ("T05", "会话与 herdr-core 终端后端", ["T03"], ["P0-010", "P0-011", "P0-012", "P0-014", "P0-015", "P0-016", "P0-017", "P0-018", "P0-020", "P0-037"],
     "能起一个跑着编程助手的终端，读它的输出、关掉它、误关后找回接回会话"),
    ("T06", "Codex provider 与助手契约", ["T03"], ["P0-021", "P0-022", "P0-023", "P0-024", "P0-025", "P0-026", "P0-027", "P1-004"],
     "Codex 能被挂载成可编排的助手，能力与工具白名单能配，多宿主扩展点留着"),
    ("T07", "派工与收回结果", ["T02", "T05", "T06"], ["P0-001", "P0-002"],
     "派一个任务出去，AI 干完能把结果收回来并按原单号取回"),
    ("T08", "证据与证据包", ["T07"], ["P0-039", "P0-041", "P0-070"],
     "收回的结论挂上来源文件行号与验收命令，建议与已验证分开放"),
    ("T09", "只读投影与状态服务", ["T02"], ["P0-038", "P0-064", "P0-056"],
     "协调状态由事件重放得出只读投影，写入走路由，外部能查健康与订阅事件"),
    ("T10", "人工放行闸", ["T08"], ["P0-030"],
     "危险步骤执行前必须经审批门放行，未批准不落库"),
    ("T11", "任务、认领与回执", ["T07"], ["P0-003", "P0-004", "P0-005"],
     "任务能被列出、新建、认领、更新、提交结算，回执能按操作号读回"),
    ("T12", "执行租约、幂等与上下文上限", ["T11"], ["P0-007", "P1-015", "P1-018"],
     "并发获取同一租约只有一个成功，重复提交不重复结算，回合信封限定上下文与预算，超上限的上下文被裁剪并记录"),
    ("T13", "交接与同伴目录", ["T12"], ["P0-006", "P0-009"],
     "任务能打包交给另一个智能体并接管，同伴目录能校正实测能力"),
    ("T14", "配额账本与该不该跑", ["T11"], ["P0-008", "P0-046", "P1-017"],
     "能看到各智能体算力配额并判定该不该跑，账本扣费与冲正收支平衡"),
    ("T15", "流程定义与运行", ["T02", "T09"], ["P0-028", "P0-029", "P0-031", "P0-032", "P1-005", "P1-006", "P1-007", "P1-008", "P1-009", "P1-010", "P1-011", "P1-012", "P1-013", "P1-016", "P1-021"],
     "能用 YAML 写流程并跑起来，看进度、中断后接着跑或重放某一步"),
    ("T16", "定时调度", ["T15"], ["P0-112", "P0-113", "P0-114", "P0-115", "P0-116"],
     "定时任务能登记、启停、手动立刻跑，到点自动触发一条流程"),
    ("T17", "宿主配置继承与记忆只读展示", ["T07"],
     ["P1-069"],
     "museloop 起的 codex 会话继承宿主自己的配置与 hook，记忆行为与直接开 codex 一致；设置页能只读看到宿主记忆接入的状态；museloop 的库里没有记忆表"),
    ("T18", "对外 MCP：派工与任务决策", ["T07", "T11"], ["P0-050", "P0-051", "P0-052", "P0-059", "P0-060", "P0-061", "P0-062", "P0-063", "P1-030"],
     "Codex 能反过来调 museloop 派工、列可做任务、认领结算，重复派发不重复执行"),
    ("T19", "对外 MCP：终端与交接", ["T18"], ["P0-053", "P0-054", "P0-055", "P0-057", "P0-058", "P1-026", "P1-028"],
     "Codex 能通过 MCP 起会话、读终端输出、发消息、上报完成、取回交接结果"),
    ("T20", "终端实时通道", ["T05"], ["P0-013", "P0-019"],
     "浏览器里能看终端实时输出并打字干预，输出按窗口滚动保留"),
    ("T21", "Web 面板骨架与总览", ["T08", "T09"], ["P0-067", "P0-068", "P0-069", "P0-072", "P0-073"],
     "面板能看总览、Agent 列表、任务看板、功能总览与设置，全中文"),
    ("T22", "Web 会话、目标与事件页", ["T15", "T21"], ["P1-031", "P1-032", "P1-034", "P1-035"],
     "会话时间线、目标看板、事件流检索、技能与提示词页能用"),
    ("T23", "安全、令牌与断网", ["T02"], ["P0-074", "P0-075", "P0-076", "P0-077", "P0-078", "P1-036", "P1-037", "P1-038", "P1-040"],
     "令牌限定能力范围，越权被拒，私有上下文扫干净，一键断网生效"),
    ("T24", "技能包、插件钩子与能力包", ["T09"], ["P0-079", "P0-080", "P0-081", "P1-041", "P1-042", "P1-043", "P1-046", "P1-047", "P1-048", "P1-049", "P1-065"],
     "技能说明包能装能卸能列，插件能注册校验卸载并挂到事件上，能力包与领域包可校验"),
    ("T25", "契约套件与验证树", ["T05", "T06", "T17"], ["P0-092", "P0-094"],
     "每个外部依赖有契约条目并逐条断言，验证树能打印依赖到用例的映射"),
    ("T26", "合并门禁与 CI", ["T01", "T25"], ["P0-084", "P1-050", "P1-051", "P1-055", "P1-056", "P1-058", "P1-059"],
     "合并前门禁拦住不合格提交，CI 跑单测风格扫描并按改动范围选测试集"),
    ("T27", "形式化不变量、基准与进度哨兵", ["T02"], ["P0-089", "P0-093", "P1-052", "P1-053", "P1-054", "P1-057"],
     "关键不变量有形式化模型并回归，基准四臂能出并发与容量闸门结论，进度偏离只产记录不回写"),
    ("T28", "体检、评审闭环与自升级", ["T04", "T05", "T26"], ["P0-083", "P0-085", "P0-086", "P0-087", "P0-088", "P0-090", "P1-063"],
     "体检给出就绪度评分与缺什么，开工前能提示还缺哪些能力，评审能按精确提交取证并检出分支漂移"),
    ("T29", "Diff 汇总与留言", ["T08"], ["P0-071"],
     "多个 agent 的产出能合并成一个汇总，逐块看并留言，冲突未留言不许合"),
    ("T30", "项目注册与跨项目汇总", ["T11", "T14"], ["P0-040", "P0-042", "P0-043", "P0-045", "P0-106", "P0-107", "P1-001", "P1-002", "P1-003", "P1-014", "P1-020", "P1-022", "P1-025"],
     "项目能注册并有本地状态目录，全局注册表可路由，跨项目能汇总目标与风险"),
    ("T31", "流程方法内化：技能绑定、并行调度与模板", ["T15", "T24"],
     ["P1-066", "P1-067", "P1-068"],
     "流程步骤能绑定本机技能文件路径与执行命令；同组无依赖的票能并行派出、有依赖的等前驱；随时能看就绪票与被挡住的票；内置「出规格、拆票、并行实现、双轴评审」模板一键生成流程定义；每步产出挂到证据页可回看。"
     "技能目录扫两处：`~/.codex/skills/` 与 `~/.codex/plugins/cache/mattpocock/mattpocock-skills/*/skills/{engineering,productivity}/`，"
     "记录绝对路径与来源；`chief-of-staff` 靠相对路径引用兄弟技能，同父目录才解析得到，扫描时把这一层依赖一起校验"),
]


def 读规格():
    表 = {}
    for 行 in (ROOT / "docs" / "功能规格-P0.md").read_text(encoding="utf-8").splitlines():
        if not re.match(r"^\| P[01]-\d+ \|", 行):
            continue
        c = [t.strip() for t in 行.strip("|").split("|")]
        表[c[0]] = {"域": c[1], "说明": c[2], "验收": c[7], "留": c[8] == "留"}
    return 表


def main():
    规格 = 读规格()
    留 = {k for k, v in 规格.items() if v["留"]}
    覆盖 = {}
    for 编号, _, _, 规, _ in 票:
        for s in 规:
            覆盖.setdefault(s, []).append(编号)
    缺 = sorted(留 - set(覆盖))
    多 = {k: v for k, v in 覆盖.items() if len(v) > 1}
    多余 = sorted(set(覆盖) - 留)
    print(f"票 {len(票)} 张，规格留项 {len(留)} 条")
    print("未覆盖:", 缺)
    print("重复覆盖:", 多)
    print("引用了已砍的:", 多余)
    # 阻塞边自检：被阻塞的票必须存在且排在前面
    位置 = {t[0]: i for i, t in enumerate(票)}
    for 编号, 标题, 阻塞, _, _ in 票:
        for b in 阻塞:
            assert b in 位置, f"{编号} 依赖不存在的 {b}"
            assert 位置[b] < 位置[编号], f"{编号} 依赖了后面的 {b}"
    print("阻塞边自检通过")
    # 无阻塞的票（可立即开工）
    print("可立即开工:", [t[0] for t in 票 if not t[2]])
    查文件域冲突()
    查目录归属()


# 文件域 = 这张票独占的文件或目录。
# 并行开工的前提是文件域不重叠（全局 AGENTS.md「工作方式」一节）。
# 第一波四张票在票图上零阻塞，但都要碰 pyproject.toml、包结构、cli/main.py、paths.py、config.py；
# 2026-12-10 决定：T03 独占共享骨架，其余票只在自己的文件域里写代码。
文件域 = {
    "T01": ["src/museloop/verify/", "src/museloop/cli/verify.py", "src/museloop/cli/feature.py",
            "features/", "tests/unit/", "tests/integration/"],
    "T02": ["src/museloop/domain/", "src/museloop/adapters/db/", "src/museloop/events/"],
    "T03": ["pyproject.toml", "src/museloop/__init__.py", "src/museloop/__main__.py",
            "src/museloop/paths.py", "src/museloop/config.py",
            "src/museloop/cli/main.py", "src/museloop/cli/admin.py", "src/museloop/cli/config.py",
            "src/museloop/adapters/config/"],
    "T04": ["src/museloop/cli/", "src/museloop/api/app.py", "src/museloop/api/routers/",
            "src/museloop/api/sse.py", "web/src/app/"],
    "T05": ["src/museloop/adapters/herdr/", "src/museloop/cli/session.py", "src/museloop/cli/terminal.py",
            "tests/contract/herdr/"],
    "T06": ["src/museloop/adapters/codex/", "src/museloop/cli/provider.py", "src/museloop/cli/agent.py",
            "tests/contract/codex/"],
    "T07": ["src/museloop/core/delegate/", "src/museloop/cli/delegate.py"],
    "T08": ["src/museloop/core/evidence/", "src/museloop/cli/evidence.py", "src/museloop/cli/goal.py"],
    "T09": ["src/museloop/core/projection/readers.py", "src/museloop/api/projections.py"],
    "T10": ["src/museloop/core/approval/", "src/museloop/cli/approve.py"],
    "T11": ["src/museloop/core/task/", "src/museloop/cli/todo.py", "src/museloop/cli/handoff.py"],
    "T12": ["src/museloop/core/lease/", "src/museloop/cli/lease.py"],
    "T13": ["src/museloop/core/peer/", "src/museloop/cli/peers.py"],
    "T14": ["src/museloop/core/quota/", "src/museloop/cli/quota.py"],
    "T15": ["src/museloop/core/flow/", "src/museloop/cli/flow.py", "src/museloop/cli/schedule.py"],
    "T16": ["src/museloop/scheduler/"],
    "T17": ["src/museloop/adapters/skills/scan.py", "src/museloop/cli/skills.py", "src/museloop/cli/plugin.py"],
    "T18": ["src/museloop/mcp/tools/", "src/museloop/mcp/tools/task.py"],
    "T19": ["src/museloop/mcp/terminal.py"],
    "T20": ["src/museloop/api/ws.py"],
    "T21": ["web/src/store/", "web/src/api/", "web/src/components/"],
    "T22": ["web/src/pages/"],
    "T23": ["src/museloop/core/security/", "src/museloop/api/deps.py"],
    "T24": ["src/museloop/core/skillref/binding.py", "src/museloop/adapters/skills/bind.py"],
    "T25": ["tests/contract/mcp/", "tests/e2e/"],
    "T26": [".github/workflows/"],
    "T27": ["src/museloop/core/invariants/", "src/museloop/core/projection/sentinel.py"],
    "T28": ["src/museloop/doctor/"],
    "T29": ["src/museloop/cli/history.py"],
    "T30": ["src/museloop/cli/project.py", "src/museloop/cli/registry.py"],
    "T31": ["src/museloop/core/skillref/flow_binding.py", "src/museloop/core/frontier/schedule.py"],
}


def 查文件域冲突():
    """两两比文件域前缀，重叠即冲突（一个路径是另一个的前缀也算）。"""
    冲突 = []
    编号表 = list(文件域)
    for i, a in enumerate(编号表):
        for b in 编号表[i + 1:]:
            for pa in 文件域[a]:
                for pb in 文件域[b]:
                    if not (pa.startswith(pb) or pb.startswith(pa)):
                        continue
                    # 目录被拆成目录 + 其下的文件时不算冲突：
                    # 「A/ 归甲，A/x.py 归乙」是合法的分工，目录本身只被甲碰过。
                    if pa.endswith("/") and pb.startswith(pa) and pb != pa:
                        continue
                    if pb.endswith("/") and pa.startswith(pb) and pa != pb:
                        continue
                    冲突.append((a, b, pa, pb))
    if 冲突:
        print("文件域冲突:")
        for a, b, pa, pb in 冲突:
            print(f"  {a} ⟷ {b}：{pa} 与 {pb}")
    else:
        print("文件域自检通过")
    return 冲突


def 查目录归属():
    """同一个目录不能被两张票同时声明为「整目录归我」。

    上一条的例外允许「A/ 归甲、A/x.py 归乙」，但如果甲乙两票都声明了整目录，
    例外会把它放过。所以这里单独查一遍整目录的重叠。
    """
    冲突 = []
    编号表 = list(文件域)
    for i, a in enumerate(编号表):
        for b in 编号表[i + 1:]:
            整目录 = {p for p in 文件域[a] if p.endswith("/")}
            整目录 |= {p for p in 文件域[b] if p.endswith("/")}
            for pa in 整目录:
                for pb in 整目录:
                    if pa == pb and pa in 文件域[a] and pa in 文件域[b]:
                        冲突.append((a, b, pa, pa))
    if 冲突:
        print("整目录被多票声明:")
        for a, b, pa, _ in 冲突:
            print(f"  {a} ⟷ {b}：{pa}")
    else:
        print("整目录归属自检通过")
    return 冲突


if __name__ == "__main__":
    main()
