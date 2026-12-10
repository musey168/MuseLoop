"""反例配置：故意违反不变量的配置，加载后能复现出违反结论。

反例放在 JSON 里（``counterexamples.json``），改配置不用改代码。
每个反例指明要查哪条不变量与喂什么数据，跑一遍检查器就该报出问题。
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

from museloop.core.invariants.checker import (
    APPROVAL_GATED,
    EVENTS_APPEND_ONLY,
    IDEMPOTENCY_UNIQUE,
    LEASE_EXCLUSIVE,
    InvariantViolation,
    check_approval_gated_write,
    check_event_append_only,
    check_idempotency_unique,
    check_lease_mutual_exclusion,
)
from museloop.core.invariants.model import (
    ApprovalRecord,
    EventRecord,
    LeaseRecord,
    TaskRecord,
)

COUNTEREXAMPLE_FILE = Path(__file__).with_name("counterexamples.json")


@dataclass(frozen=True)
class Counterexample:
    """一条反例配置。"""

    name: str
    invariant: str
    description: str
    data: dict


def load_counterexamples(path: Path | None = None) -> list[Counterexample]:
    """读反例配置。"""
    source = Path(path) if path is not None else COUNTEREXAMPLE_FILE
    raw = json.loads(source.read_text(encoding="utf-8"))
    return [
        Counterexample(
            name=item["名称"],
            invariant=item["不变量"],
            description=item["说明"],
            data=item["数据"],
        )
        for item in raw["反例"]
    ]


def _task(data: dict) -> TaskRecord:
    return TaskRecord(
        id=data.get("id", ""),
        idempotency_key=data.get("idempotency_key"),
        lease_id=data.get("lease_id"),
        status=data.get("status", "待认领"),
    )


def _lease(data: dict) -> LeaseRecord:
    return LeaseRecord(
        id=data.get("id", ""),
        task_id=data.get("task_id", ""),
        agent_id=data.get("agent_id", ""),
        status=data.get("status", "持有中"),
    )


def _event(data: dict) -> EventRecord:
    return EventRecord(
        seq=int(data.get("seq", 0)),
        id=data.get("id", ""),
        event_type=data.get("event_type", ""),
        aggregate_type=data.get("aggregate_type", ""),
        aggregate_id=data.get("aggregate_id", ""),
        payload=data.get("payload", {}),
    )


def _approval(data: dict) -> ApprovalRecord:
    return ApprovalRecord(
        id=data.get("id", ""),
        gate_name=data.get("gate_name", ""),
        status=data.get("status", "待批"),
    )


def reproduce(counterexample: Counterexample) -> list[InvariantViolation]:
    """跑一遍反例配置，返回它实际触发的违反项。

    反例要是没触发任何违反，说明反例本身失效了，这是要报出来的问题。
    """
    data = counterexample.data
    if counterexample.invariant == IDEMPOTENCY_UNIQUE:
        tasks = [_task(item) for item in data.get("任务", [])]
        return check_idempotency_unique(tasks)
    if counterexample.invariant == LEASE_EXCLUSIVE:
        leases = [_lease(item) for item in data.get("租约", [])]
        return check_lease_mutual_exclusion(leases)
    if counterexample.invariant == EVENTS_APPEND_ONLY:
        events = [_event(item) for item in data.get("事件", [])]
        baseline = [_event(item) for item in data.get("基线事件", [])] or None
        return check_event_append_only(events, baseline)
    if counterexample.invariant == APPROVAL_GATED:
        approvals = [_approval(item) for item in data.get("审批", [])]
        written = list(data.get("已写闸门", []))
        return check_approval_gated_write(approvals, written)
    raise ValueError("不认识的不变量：{}".format(counterexample.invariant))
