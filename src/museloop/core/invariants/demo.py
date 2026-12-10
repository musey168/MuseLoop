"""T27 的演示脚本：一条命令看清这三样东西。

    python -m museloop.core.invariants.demo

演示三件事，对应票面的验收条：

1. 关键不变量有形式化模型并能回归（Lean 装了就跑 Lean，没装就退回 Python 判定）
2. 基准四臂能出并发与容量闸门结论
3. 进度偏离只产记录不回写

脚本只读不写：不碰状态库，不改任何文件。
"""

from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

from museloop.core.invariants import (
    APPROVAL_GATED,
    EVENTS_APPEND_ONLY,
    IDEMPOTENCY_UNIQUE,
    LEASE_EXCLUSIVE,
    ApprovalRecord,
    ArmConfig,
    EventRecord,
    LeaseRecord,
    TaskRecord,
    admit,
    attribute_cost,
    check_all,
    four_arm_configs,
    judge_gate,
    load_counterexamples,
    reproduce,
    run_four_arm,
)
from museloop.core.invariants.legacy import LegacySymbol, verify_retired
from museloop.core.invariants.ratchet import (
    ModuleBudget,
    SmokeProfile,
    check_budgets,
    check_profiles,
)
from museloop.core.projection.sentinel import (
    MODE_SHADOW,
    ProgressSnapshot,
    SentinelPolicy,
    watch,
)

# 不变量的人话名
INVARIANT_LABELS = {
    IDEMPOTENCY_UNIQUE: "幂等键唯一：同一个幂等键不能挂到两张票上",
    LEASE_EXCLUSIVE: "租约互斥：一张票同一时刻只允许一个持有者",
    EVENTS_APPEND_ONLY: "事件只追加：序号递增，历史不许改写",
    APPROVAL_GATED: "审批未过不落库：没放行的闸不能写内容",
}


def _section(title: str) -> None:
    print()
    print("── {} ──".format(title))


def demo_invariants() -> None:
    """一：四条关键不变量成立，反例能复现。"""
    _section("一、关键不变量")

    violations = check_all(
        tasks=[TaskRecord(id="甲", idempotency_key="键一")],
        leases=[LeaseRecord(id="租约一", task_id="任务甲", agent_id="智能体一")],
        events=[
            EventRecord(
                seq=1,
                id="事件一",
                event_type="任务.认领",
                aggregate_type="任务",
                aggregate_id="任务甲",
            ),
        ],
        approvals=[ApprovalRecord(id="闸门一", gate_name="删库", status="已放行")],
        written_gate_ids=["闸门一"],
    )
    print("合法状态下查四条不变量：{} 条违反".format(len(violations)))

    for label in INVARIANT_LABELS.values():
        print("  · {}".format(label))

    print()
    print("反例配置复现：")
    for config in load_counterexamples():
        violated = reproduce(config)
        verdict = "已复现" if violated else "未复现"
        print("  ［{}］{}：{}".format(verdict, config.name, INVARIANT_LABELS[config.invariant]))


def _find_lake() -> str | None:
    """找 lake 命令。先看 PATH，再看 elan 的默认装法（~/.elan/bin）。"""
    candidate = shutil.which("lake")
    if candidate:
        return candidate
    elan_dir = Path.home() / ".elan" / "bin" / "lake"
    if elan_dir.is_file():
        return str(elan_dir)
    return None


def demo_lean() -> None:
    """一之二：Lean 形式化模型。没装 Lean 就说实话，不假装通过。"""
    _section("一之二、Lean 4 形式化模型")

    lake = _find_lake()
    if lake is None:
        print("本机没装 Lean 4（elan/lake 都没找到）。")
        print("不变量改由 Python 判定验证（本票的主交付，pytest 覆盖）。")
        print("装上之后跑：cd lean && lake build && lake exe check")
        return

    print("找到 Lean 工具链：{}".format(lake))
    repo_root = Path(__file__).resolve().parents[4]
    lean_dir = repo_root / "lean"
    result = subprocess.run(
        [lake, "exe", "check"],
        cwd=lean_dir,
        capture_output=True,
        text=True,
    )
    print(result.stdout.strip())
    if result.returncode != 0:
        print(result.stderr.strip())
        print("Lean 侧没跑通：退出码 {}".format(result.returncode))
    else:
        print("Lean 侧全部反例复现成功。")


def demo_benchmark() -> None:
    """二：同一场景四组配置对照，出并发与容量闸门结论。"""
    _section("二、基准四臂")

    source_revision = "v0.1.0-demo"
    config = four_arm_configs(source_revision, max_concurrency=4, token_capacity=1000)
    study = run_four_arm("同一场景", config, source_revision, requests_per_arm=10, tokens_per_request=100)

    print("场景：{}　源版本：{}".format(study.scenario, source_revision))
    print("臂　　　　跑完　拒掉　并发峰值　用量　成本")
    for arm in study.arms:
        print(
            "  {:<8}　{:>4}　{:>4}　{:>6}　{:>6}　{:>6.1f}".format(
                arm.arm,
                arm.completed,
                arm.rejected,
                arm.peak_concurrency,
                arm.tokens_used,
                arm.cost,
            )
        )

    print()
    print("成本归因（实验臂@源版本）：")
    for key, amount in attribute_cost(study).items():
        print("  {}：{:.1f}".format(key, amount))

    verdict = judge_gate(study)
    print()
    print("闸门结论：{}（{}）".format(verdict.verdict, verdict.reason))

    # 超容量的情形：被拒并留回执
    print()
    print("超容量试一下：")
    small_capacity = ArmConfig("对照组", source_revision, max_concurrency=2, token_capacity=100)
    admitted, rejected = admit(small_capacity, 500, "操作号-演示")
    print("  请求 500，容量 100 → {}".format("准入" if admitted else "拒绝"))
    if rejected is not None:
        print("  拒绝回执：{}｜{}｜{}".format(rejected.arm, rejected.source_revision, rejected.reason))


def demo_sentinel() -> None:
    """三：进度偏离只产漂移回执，不改状态。"""
    _section("三、进度哨兵（影子模式）")

    snapshots = [
        ProgressSnapshot(task_id="任务甲", expected_progress=1.0, actual_progress=0.2),
        ProgressSnapshot(task_id="任务乙", expected_progress=1.0, actual_progress=0.9),
    ]
    receipts = watch(snapshots, SentinelPolicy(mode=MODE_SHADOW))

    print("看了 {} 份快照，产出 {} 条漂移回执：".format(len(snapshots), len(receipts)))
    for entry in receipts:
        print("  · [{}] {}".format(entry.severity, entry.message))
    print()
    print("影子模式只产记录，不回写状态：本次没有对任务做任何改动。")


def demo_legacy() -> None:
    """四：含遗留符号的差异被判失败。"""
    _section("四、遗留代码校验")

    retired = [LegacySymbol(name="old_dispatch", retired_in="v0.3", note="旧的派工实现")]
    diff_text = """diff --git a/a.py b/a.py
--- a/a.py
+++ b/a.py
@@ -1,2 +1,3 @@
 x = 1
++y = old_dispatch(2)
"""
    findings = verify_retired(diff_text, retired)
    print("差异里有 {} 处遗留符号 → {}".format(len(findings), "判失败" if findings else "通过"))
    for entry in findings:
        print("  · {}:{}　{}".format(entry.path, entry.line_number, entry.symbol))


def demo_ratchet() -> None:
    """五：超预算模块被拦下；每个档案有命令与理由。"""
    _section("五、可维护性棘轮与冒烟档案")

    budgets = [
        ModuleBudget(module="museloop/core/projection", max_lines=200, current_lines=260),
        ModuleBudget(module="museloop/domain", max_lines=300, current_lines=280),
    ]
    findings = check_budgets(budgets)
    print("模块预算检查：{} 个超预算".format(len(findings)))
    for entry in findings:
        print("  · {}".format(entry))

    profiles = [
        SmokeProfile(
            name="核心不变量",
            commands=["pytest tests/unit/test_invariants.py"],
            reason="四条关键不变量是别的正确性的地基",
        ),
        SmokeProfile(name="缺理由的档案", commands=["pytest -q"], reason="  "),
    ]
    profile_findings = check_profiles(profiles)
    print()
    print("冒烟档案检查：{} 个不合格".format(len(profile_findings)))
    for entry in profile_findings:
        print("  · {}".format(entry))


def main() -> int:
    """跑一遍演示。"""
    print("T27 演示：形式化不变量、基准四臂、进度哨兵")
    demo_invariants()
    demo_lean()
    demo_benchmark()
    demo_sentinel()
    demo_legacy()
    demo_ratchet()
    print()
    print("演示完毕。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
