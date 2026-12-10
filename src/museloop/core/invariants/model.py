"""四条关键不变量的模型（规格 6.7 节）。

幂等键唯一、租约互斥、事件只追加、审批未过不落库。
每条不变量都是一个布尔性质：输入是纯数据结构，输出是成立或不成立。
性质本身不抛错，判定与报错分开在 ``checker.py``。

术语口径见仓库根目录 ``GLOSSARY.md``。
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any


@dataclass(frozen=True)
class TaskRecord:
    """一张任务票。``idempotency_key`` 为空表示这张票不是幂等派发来的。"""

    id: str
    idempotency_key: str | None = None
    lease_id: str | None = None
    status: str = "待认领"


@dataclass(frozen=True)
class LeaseRecord:
    """一条租约。``status`` 为「持有中」才算占着任务。"""

    id: str
    task_id: str
    agent_id: str
    status: str = "持有中"


@dataclass(frozen=True)
class EventRecord:
    """一条事件。事件只追加：``seq`` 定了以后内容就不许变。"""

    seq: int
    id: str
    event_type: str
    aggregate_type: str
    aggregate_id: str
    payload: dict[str, Any] = field(default_factory=dict)


@dataclass(frozen=True)
class ApprovalRecord:
    """一条审批。``status`` 决定待批内容能不能落库。"""

    id: str
    gate_name: str
    status: str = "待批"


# 审批的三种状态，与 ``approvals.status`` 的枚举一致
APPROVAL_PENDING = "待批"
APPROVAL_GRANTED = "已放行"
APPROVAL_REJECTED = "已拒绝"

# 租约占着任务时的状态
LEASE_ACTIVE = "持有中"


def event_fingerprint(event: EventRecord) -> str:
    """事件内容的指纹，用来判断一条事件有没有被改写。"""
    return "{}|{}|{}|{}|{}".format(
        event.id,
        event.event_type,
        event.aggregate_type,
        event.aggregate_id,
        sorted(event.payload.items()),
    )


def check_idempotency_keys_unique(tasks: list[TaskRecord]) -> bool:
    """幂等键唯一：同一个幂等键不能挂到两张任务票上。

    没有幂等键的票不参与去重。
    """
    seen: set[str] = set()
    for task in tasks:
        key = task.idempotency_key
        if key is None:
            continue
        if key in seen:
            return False
        seen.add(key)
    return True


def check_lease_holders_exclusive(leases: list[LeaseRecord]) -> bool:
    """租约互斥：同一张任务同一时刻只允许一个持有者。

    已释放、已过期的租约不算占用。
    """
    holders: set[str] = set()
    for lease in leases:
        if lease.status != LEASE_ACTIVE:
            continue
        if lease.task_id in holders:
            return False
        holders.add(lease.task_id)
    return True


def check_events_append_only(
    events: list[EventRecord], baseline: list[EventRecord] | None = None
) -> bool:
    """事件只追加：序号严格递增，且基线里的事件一条都没被改写或删掉。

    ``baseline`` 给的是改动之前的事件快照；不给就只查序号递增。
    """
    last_seq = 0
    for event in events:
        if event.seq <= last_seq:
            return False
        last_seq = event.seq

    if baseline is None:
        return True

    by_seq = {event.seq: event for event in events}
    for old in baseline:
        current = by_seq.get(old.seq)
        if current is None:
            return False
        if event_fingerprint(current) != event_fingerprint(old):
            return False
    return True


def check_approval_gate(
    approvals: list[ApprovalRecord], written_gate_ids: list[str]
) -> bool:
    """审批未过不落库：写进去的每一道闸，对应审批都得是「已放行」。

    找不到审批记录也算没过：没批过就不许落库。
    """
    granted = {
        approval.id for approval in approvals if approval.status == APPROVAL_GRANTED
    }
    return all(gate_id in granted for gate_id in written_gate_ids)
