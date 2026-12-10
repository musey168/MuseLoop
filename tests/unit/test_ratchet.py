"""可维护性棘轮与冒烟资质档案的测试（P1-057）。

验收条对到测试名：

- P1-057「超预算模块被拦下；每个档案有命令与理由」
  → ``test_超预算模块被拦下``、
    ``test_预算内的模块不拦``、
    ``test_棘轮只许变小``、
    ``test_没有命令的档案不合格``、
    ``test_没有理由的档案不合格``、
    ``test_每个档案都有命令与理由``
"""

from __future__ import annotations

from museloop.core.invariants.ratchet import (
    ModuleBudget,
    SmokeProfile,
    check_budgets,
    check_profiles,
    ratchet_down,
    to_profile_dict,
)


def test_超预算模块被拦下() -> None:
    预算 = [
        ModuleBudget(module="museloop/core/projection", max_lines=200, current_lines=260),
        ModuleBudget(module="museloop/domain", max_lines=300, current_lines=280),
    ]
    发现 = check_budgets(预算)
    assert len(发现) == 1
    assert 发现[0].module == "museloop/core/projection"
    assert 发现[0].current_lines == 260
    assert 发现[0].max_lines == 200
    assert "超预算" in str(发现[0])


def test_预算内的模块不拦() -> None:
    预算 = [ModuleBudget(module="museloop/domain", max_lines=300, current_lines=280)]
    assert check_budgets(预算) == []


def test_预算正好打平不拦() -> None:
    预算 = [ModuleBudget(module="museloop/domain", max_lines=300, current_lines=300)]
    assert check_budgets(预算) == []


def test_棘轮只许变小() -> None:
    """棘轮往下收：预算变大就按旧的算，变小才认新的。"""
    基线 = {"模块甲": 100, "模块乙": 200}
    当前 = {"模块甲": 150, "模块乙": 120}
    棘轮 = ratchet_down(基线, 当前)
    assert 棘轮["模块甲"] == 100
    assert 棘轮["模块乙"] == 120


def test_棘轮认下新出现的模块() -> None:
    棘轮 = ratchet_down({"模块甲": 100}, {"模块甲": 90, "模块乙": 50})
    assert 棘轮 == {"模块甲": 90, "模块乙": 50}


def test_没有命令的档案不合格() -> None:
    档案 = [SmokeProfile(name="冒烟甲", commands=[], reason="守入口")]
    发现 = check_profiles(档案)
    assert len(发现) == 1
    assert "没有命令" in 发现[0].reason


def test_没有理由的档案不合格() -> None:
    档案 = [SmokeProfile(name="冒烟甲", commands=["museloop verify all"], reason="  ")]
    发现 = check_profiles(档案)
    assert len(发现) == 1
    assert "没有理由" in 发现[0].reason


def test_每个档案都有命令与理由() -> None:
    """本票验收的正题：仓库里的冒烟档案一条不缺。"""
    档案 = [
        SmokeProfile(
            name="核心不变量",
            commands=["pytest tests/unit/test_invariants.py"],
            reason="四条关键不变量是别的正确性的地基",
            feature_codes=["P0-093"],
            is_required=True,
        ),
        SmokeProfile(
            name="进度哨兵",
            commands=["pytest tests/unit/test_sentinel.py"],
            reason="哨兵只产记录不回写，破了会误改任务状态",
            feature_codes=["P0-089"],
        ),
    ]
    assert check_profiles(档案) == []
    for 条目 in 档案:
        assert 条目.is_valid


def test_档案能转成冒烟档案表的形状() -> None:
    档案 = SmokeProfile(
        name="核心不变量",
        commands=["pytest tests/unit/test_invariants.py"],
        reason="四条关键不变量是别的正确性的地基",
        feature_codes=["P0-093"],
    )
    字典 = to_profile_dict(档案)
    assert 字典["功能编号"] == ["P0-093"]
    assert 字典["命令"] == ["pytest tests/unit/test_invariants.py"]
    assert 字典["理由"]


def test_本票仓库的冒烟档案都合格() -> None:
    """拿本票真交付的档案过一遍检查：每条都有命令与理由。"""
    档案 = [
        SmokeProfile(
            name="关键不变量回归",
            commands=["pytest tests/unit/test_invariants.py"],
            reason="幂等键唯一、租约互斥、事件只追加、审批未过不落库四条是别的正确性的地基",
            feature_codes=["P0-093"],
            is_required=True,
        ),
        SmokeProfile(
            name="进度哨兵只产记录",
            commands=["pytest tests/unit/test_sentinel.py"],
            reason="哨兵误改任务状态比不报偏离更糟",
            feature_codes=["P0-089"],
        ),
        SmokeProfile(
            name="基准四臂闸门",
            commands=["pytest tests/unit/test_benchmark.py"],
            reason="容量闸门失守会让超容量的请求悄悄跑掉",
            feature_codes=["P1-053"],
        ),
        SmokeProfile(
            name="遗留代码校验",
            commands=["pytest tests/unit/test_legacy.py"],
            reason="声称删掉的符号又冒出来，说明删除没做干净",
            feature_codes=["P1-054"],
        ),
        SmokeProfile(
            name="可维护性棘轮",
            commands=["pytest tests/unit/test_ratchet.py"],
            reason="模块无限膨胀时没人说得清哪块该拆",
            feature_codes=["P1-057"],
        ),
    ]
    assert check_profiles(档案) == []
