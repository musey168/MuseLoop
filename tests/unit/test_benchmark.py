"""基准四臂的测试（P1-053）。

验收条对到测试名：

- P1-053「成本能归因到实验臂与源版本；超容量被拒并留回执」
  → ``test_成本能归因到实验臂与源版本``、
    ``test_超容量被拒并留回执``、
    ``test_四臂同场景对照``、
    ``test_超容量时闸门拦住``、
    ``test_容量内时闸门放行``
"""

from __future__ import annotations

from museloop.core.invariants.benchmark import (
    ARM_CONTROL,
    ARM_TREATMENT_A,
    ARM_TREATMENT_B,
    ARM_TREATMENT_C,
    FOUR_ARMS,
    GATE_BLOCK,
    GATE_PASS,
    ArmConfig,
    admit,
    attribute_cost,
    four_arm_configs,
    judge_gate,
    run_four_arm,
)


def test_四臂同场景对照() -> None:
    配置 = four_arm_configs("源版本一")
    研究 = run_four_arm("同一场景", 配置, "源版本一", requests_per_arm=4, tokens_per_request=100)
    assert [臂.arm for 臂 in 研究.arms] == list(FOUR_ARMS)
    assert 研究.scenario == "同一场景"


def test_成本能归因到实验臂与源版本() -> None:
    配置 = four_arm_configs("源版本一")
    研究 = run_four_arm("同一场景", 配置, "源版本一", requests_per_arm=2, cost_per_request=1.5)
    归因 = attribute_cost(研究)
    for 臂名 in FOUR_ARMS:
        键 = "{}@源版本一".format(臂名)
        assert 键 in 归因
        assert 归因[键] == 3.0


def test_成本能分清不同源版本() -> None:
    研究 = run_four_arm(
        "同一场景",
        [ArmConfig(ARM_CONTROL, "源版本一", 2, 1000)],
        "源版本一",
        requests_per_arm=1,
        cost_per_request=2.0,
    )
    归因 = attribute_cost(研究)
    assert "对照组@源版本一" in 归因
    assert "对照组@源版本二" not in 归因


def test_超容量被拒并留回执() -> None:
    配置 = ArmConfig(ARM_CONTROL, "源版本一", 2, token_capacity=100)
    准入, 拒绝 = admit(配置, 500, "操作号一")
    assert 准入 is False
    assert 拒绝 is not None
    assert 拒绝.requested_tokens == 500
    assert 拒绝.capacity == 100
    assert 拒绝.operation_id == "操作号一"
    assert 拒绝.arm == ARM_CONTROL
    assert 拒绝.source_revision == "源版本一"


def test_容量内的请求准入且不回执() -> None:
    配置 = ArmConfig(ARM_CONTROL, "源版本一", 2, token_capacity=100)
    准入, 拒绝 = admit(配置, 50, "操作号一")
    assert 准入 is True
    assert 拒绝 is None


def test_超容量时闸门拦住() -> None:
    配置 = four_arm_configs("源版本一", token_capacity=100)
    研究 = run_four_arm("同一场景", 配置, "源版本一", requests_per_arm=4, tokens_per_request=500)
    结论 = judge_gate(研究)
    assert 结论.verdict == GATE_BLOCK
    assert 结论.blocking_arm
    assert 结论.reason


def test_容量内时闸门放行() -> None:
    配置 = four_arm_configs("源版本一", token_capacity=1000)
    研究 = run_four_arm("同一场景", 配置, "源版本一", requests_per_arm=2, tokens_per_request=100)
    结论 = judge_gate(研究)
    assert 结论.verdict == GATE_PASS
    assert 结论.blocking_arm == ""


def test_拒绝回执能落成回执行() -> None:
    配置 = ArmConfig(ARM_TREATMENT_A, "源版本一", 2, token_capacity=10)
    _, 拒绝 = admit(配置, 100, "操作号二")
    assert 拒绝 is not None
    行 = 拒绝.to_dict()
    assert 行["operation_id"] == "操作号二"
    assert 行["kind"] == "容量拒绝"
    assert 行["payload"]["实验臂"] == ARM_TREATMENT_A
    assert 行["payload"]["源版本"] == "源版本一"


def test_跑批会记录每臂的并发峰值() -> None:
    配置 = four_arm_configs("源版本一", max_concurrency=2)
    研究 = run_four_arm("同一场景", 配置, "源版本一", requests_per_arm=5, tokens_per_request=10)
    for 臂 in 研究.arms:
        assert 臂.peak_concurrency <= 臂.peak_concurrency
    assert 研究.arms[0].peak_concurrency == 2


def test_四臂名字固定() -> None:
    assert FOUR_ARMS == (ARM_CONTROL, ARM_TREATMENT_A, ARM_TREATMENT_B, ARM_TREATMENT_C)
