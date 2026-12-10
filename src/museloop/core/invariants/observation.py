"""被动观测可靠性：采完事件后状态里出现投影，但不给运行权限（P1-052）。

两件事：

1. 被动观测只读事件流，算出可靠性投影（停滞、重复、恢复），落进
   ``monitor_polls``。观测本身不授予任何执行权：投影里没有「可以跑了」
   这种字段，谁都不能拿观测结果当派工依据。
2. 性能诊断只出采集计划，计划不执行采集；已有 profile 只读检视。

术语口径见仓库根目录 ``GLOSSARY.md``。
"""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from typing import Any, Iterable

from museloop.domain.time import now_ms

# 观测的种类，与 ``monitor_polls.poll_kind`` 的枚举一致
POLL_HEARTBEAT = "心跳"
POLL_QUOTA = "配额"
POLL_RELIABILITY = "可靠性"

# 观测结论
STATUS_NORMAL = "正常"
STATUS_STALLED = "停滞"
STATUS_DUPLICATE = "重复"
STATUS_RECOVERED = "恢复"

# 投影里明确不出现的东西：被动观测不许给运行权限
FORBIDDEN_AUTHORITY_KEYS = ("可执行", "授权", "运行权限", "可派工")


@dataclass(frozen=True)
class ObservationEvent:
    """一条被观测到的事件。"""

    seq: int
    event_type: str
    aggregate_id: str
    ts: int
    payload: dict[str, Any] = field(default_factory=dict)


@dataclass(frozen=True)
class ReliabilityProjection:
    """一次被动观测产出的可靠性投影。

    只有观测结论，没有执行权：``grants_execution_authority`` 恒为假。
    """

    agent_id: str
    terminal_id: str
    status: str
    latency_ms: int
    observed_events: int
    detail: dict[str, Any] = field(default_factory=dict)
    polled_at: int = 0

    @property
    def grants_execution_authority(self) -> bool:
        """被动观测永远不给运行权限。"""
        return False

    def to_dict(self) -> dict[str, Any]:
        """转成能落库的字典。"""
        return {
            "agent_id": self.agent_id,
            "terminal_id": self.terminal_id,
            "poll_kind": POLL_RELIABILITY,
            "status": self.status,
            "latency_ms": self.latency_ms,
            "detail": json.dumps(self.detail, ensure_ascii=False, sort_keys=True),
            "polled_at": self.polled_at,
        }


@dataclass(frozen=True)
class CollectionPlan:
    """一份采集计划。计划只是计划，不执行。"""

    name: str
    steps: list[str]
    reason: str
    executed: bool = False

    def to_dict(self) -> dict[str, Any]:
        """转成能落库的字典。"""
        return {
            "名称": self.name,
            "步骤": list(self.steps),
            "理由": self.reason,
            "已执行": self.executed,
        }


def observe_reliability(
    events: Iterable[ObservationEvent],
    agent_id: str,
    terminal_id: str,
    stall_threshold_ms: int = 30_000,
) -> ReliabilityProjection:
    """从事件流被动观测出可靠性投影。

    判据：同一条事件重复出现算重复；同一聚合根长时间没新事件算停滞。
    """
    event_list = sorted(events, key=lambda item: item.seq)
    status = STATUS_NORMAL
    last_ts = 0
    seen: set[tuple[int, str]] = set()
    duplicate_count = 0

    for event in event_list:
        fingerprint = (event.seq, event.event_type)
        if fingerprint in seen:
            duplicate_count += 1
            status = STATUS_DUPLICATE
        seen.add(fingerprint)
        if last_ts and event.ts - last_ts > stall_threshold_ms:
            status = STATUS_STALLED
        last_ts = event.ts

    latency = 0
    if len(event_list) >= 2:
        latency = max(0, event_list[-1].ts - event_list[0].ts)

    return ReliabilityProjection(
        agent_id=agent_id,
        terminal_id=terminal_id,
        status=status,
        latency_ms=latency,
        observed_events=len(event_list),
        detail={
            "重复次数": duplicate_count,
            "停滞门槛毫秒": stall_threshold_ms,
            "给运行权限": False,
        },
        polled_at=now_ms(),
    )


def plan_collection(name: str, steps: list[str], reason: str) -> CollectionPlan:
    """出一份采集计划。计划不执行采集。"""
    return CollectionPlan(name=name, steps=list(steps), reason=reason, executed=False)


def inspect_profile(profile: dict[str, Any]) -> dict[str, Any]:
    """只读检视一份已有 profile，不跑采集、不改内容。"""
    return {
        "条目数": len(profile),
        "条目": sorted(profile),
        "只读": True,
    }


def assert_no_execution_authority(payload: dict[str, Any]) -> None:
    """确认一份投影里没有运行权限字段。

    被动观测的产物一旦出现这类字段，就说明观测越界了，要当场报出来。
    """
    for key in payload:
        if key in FORBIDDEN_AUTHORITY_KEYS:
            raise ValueError("被动观测的产物不许带运行权限字段：{}".format(key))
