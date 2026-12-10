"""进度哨兵的测试（P0-089）。

验收条对到测试名：

- P0-089「影子模式下只产出漂移回执，不改状态」
  → ``test_影子模式只产出漂移回执``、
    ``test_影子模式不改任何状态``、
    ``test_回执可转成告警行但状态库不变``、
    ``test_没偏离不产回执``、
    ``test_偏离越大越严重``
"""

from __future__ import annotations

from museloop.core.projection.sentinel import (
    DRIFT_KIND,
    MODE_ASSIST,
    MODE_SHADOW,
    DriftReceipt,
    ProgressSnapshot,
    SentinelPolicy,
    evaluate_snapshot,
    to_alert_rows,
    watch,
)


def _快照(expected: float, actual: float, task_id: str = "任务甲") -> ProgressSnapshot:
    return ProgressSnapshot(
        task_id=task_id,
        expected_progress=expected,
        actual_progress=actual,
    )


def test_影子模式只产出漂移回执() -> None:
    口径 = SentinelPolicy(mode=MODE_SHADOW)
    回执 = watch([_快照(1.0, 0.2)], 口径)
    assert len(回执) == 1
    assert 回执[0].kind == DRIFT_KIND
    assert 回执[0].detail["模式"] == MODE_SHADOW


def test_影子模式不改任何状态() -> None:
    """哨兵只读快照、只产回执，输入的快照一个字段都不能变。"""
    快照 = _快照(1.0, 0.2)
    改前 = (快照.task_id, 快照.expected_progress, 快照.actual_progress, 快照.scope)
    watch([快照], SentinelPolicy(mode=MODE_SHADOW))
    改后 = (快照.task_id, 快照.expected_progress, 快照.actual_progress, 快照.scope)
    assert 改前 == 改后


def test_回执可转成告警行但状态库不变() -> None:
    """转成告警行只是造数据，行里没有能改状态的东西。"""
    回执 = watch([_快照(1.0, 0.2)], SentinelPolicy(mode=MODE_SHADOW))
    行 = to_alert_rows(回执)
    assert len(行) == 1
    assert 行[0]["kind"] == DRIFT_KIND
    assert 行[0]["scope_id"] == "任务甲"
    assert "is_acknowledged" not in 行[0]
    assert "status" not in 行[0]


def test_没偏离不产回执() -> None:
    口径 = SentinelPolicy(drift_threshold=0.2)
    assert watch([_快照(0.8, 0.75)], 口径) == []


def test_偏离越大越严重() -> None:
    口径 = SentinelPolicy(drift_threshold=0.2, warning_threshold=0.5)
    提示 = watch([_快照(1.0, 0.7)], 口径)[0]
    警告 = watch([_快照(1.0, 0.1)], 口径)[0]
    assert 提示.severity == "提示"
    assert 警告.severity == "警告"


def test_协助模式也只产回执不回写() -> None:
    口径 = SentinelPolicy(mode=MODE_ASSIST)
    回执 = watch([_快照(1.0, 0.2)], 口径)
    assert len(回执) == 1
    assert 回执[0].detail["模式"] == MODE_ASSIST


def test_回执内容带预期与实际进度() -> None:
    回执 = watch([_快照(1.0, 0.3)], SentinelPolicy())[0]
    assert 回执.detail["预期进度"] == 1.0
    assert 回执.detail["实际进度"] == 0.3
    assert 回执.detail["偏离度"] == 0.7
    assert "落后" in 回执.message


def test_单个快照判定不偏离时返回空() -> None:
    assert evaluate_snapshot(_快照(0.9, 0.85), SentinelPolicy()) is None


def test_回执转字典后字段齐() -> None:
    回执 = DriftReceipt(
        kind=DRIFT_KIND,
        severity="提示",
        scope_type="任务",
        scope_id="任务甲",
        message="正文",
        detail={"键": "值"},
        created_at=1,
    )
    字典 = 回执.to_dict()
    assert 字典["kind"] == DRIFT_KIND
    assert 字典["severity"] == "提示"
    assert 字典["scope_type"] == "任务"
    assert 字典["scope_id"] == "任务甲"
    assert "键" in 字典["detail"]
