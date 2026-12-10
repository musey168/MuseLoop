"""被动观测可靠性的测试（P1-052）。

验收条对到测试名：

- P1-052「采完事件后状态里出现投影且不给运行权限；性能计划不执行采集」
  → ``test_采完事件后状态里出现投影``、
    ``test_投影不给运行权限``、
    ``test_性能计划不执行采集``、
    ``test_只读检视不改内容``、
    ``test_投影带运行权限字段时报错``
"""

from __future__ import annotations

import pytest

from museloop.core.invariants.observation import (
    POLL_RELIABILITY,
    STATUS_DUPLICATE,
    STATUS_NORMAL,
    STATUS_STALLED,
    ObservationEvent,
    assert_no_execution_authority,
    inspect_profile,
    observe_reliability,
    plan_collection,
)


def _事件(seq: int, ts: int, event_type: str = "派工.发出") -> ObservationEvent:
    return ObservationEvent(
        seq=seq,
        event_type=event_type,
        aggregate_id="任务甲",
        ts=ts,
    )


def test_采完事件后状态里出现投影() -> None:
    事件 = [_事件(1, 1000), _事件(2, 1100)]
    投影 = observe_reliability(事件, "智能体一", "终端一")
    assert 投影.observed_events == 2
    assert 投影.agent_id == "智能体一"
    assert 投影.terminal_id == "终端一"
    行 = 投影.to_dict()
    assert 行["poll_kind"] == POLL_RELIABILITY
    assert 行["status"] == STATUS_NORMAL


def test_投影不给运行权限() -> None:
    投影 = observe_reliability([_事件(1, 1000)], "智能体一", "终端一")
    assert 投影.grants_execution_authority is False
    assert 投影.detail["给运行权限"] is False


def test_性能计划不执行采集() -> None:
    计划 = plan_collection("性能诊断", ["采一段输出", "算一次延迟"], "定位慢在哪")
    assert 计划.executed is False
    assert 计划.steps == ["采一段输出", "算一次延迟"]
    assert 计划.reason == "定位慢在哪"
    assert 计划.to_dict()["已执行"] is False


def test_只读检视不改内容() -> None:
    profile = {"函数一": 1.0, "函数二": 2.0}
    结果 = inspect_profile(profile)
    assert 结果["条目数"] == 2
    assert 结果["条目"] == ["函数一", "函数二"]
    assert 结果["只读"] is True
    assert profile == {"函数一": 1.0, "函数二": 2.0}


def test_投影带运行权限字段时报错() -> None:
    with pytest.raises(ValueError, match="运行权限"):
        assert_no_execution_authority({"状态": "正常", "可执行": True})


def test_正常投影不带运行权限字段时通过() -> None:
    assert_no_execution_authority({"状态": "正常", "重复次数": 0})


def test_重复事件被认出来() -> None:
    事件 = [_事件(1, 1000), _事件(1, 1000)]
    投影 = observe_reliability(事件, "智能体一", "终端一")
    assert 投影.status == STATUS_DUPLICATE
    assert 投影.detail["重复次数"] == 1


def test_长时间没事件算停滞() -> None:
    事件 = [_事件(1, 1000), _事件(2, 1000 + 60_000)]
    投影 = observe_reliability(事件, "智能体一", "终端一", stall_threshold_ms=30_000)
    assert 投影.status == STATUS_STALLED


def test_投影不修改输入事件() -> None:
    事件 = [_事件(1, 1000)]
    改前 = [(item.seq, item.event_type, item.ts) for item in 事件]
    observe_reliability(事件, "智能体一", "终端一")
    assert [(item.seq, item.event_type, item.ts) for item in 事件] == 改前
