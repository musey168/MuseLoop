"""不变量检查器：把模型上的性质判定变成一条条中文结论。

检查器只读输入、只产出结论，不改任何状态。
"""

from __future__ import annotations

from dataclasses import dataclass

from museloop.core.invariants.model import (
    APPROVAL_GRANTED,
    LEASE_ACTIVE,
    ApprovalRecord,
    EventRecord,
    LeaseRecord,
    TaskRecord,
    check_approval_gate,
    check_events_append_only,
    check_idempotency_keys_unique,
    check_lease_holders_exclusive,
    event_fingerprint,
)

# 四条不变量的名字，报告与反例配置都用它
IDEMPOTENCY_UNIQUE = "幂等键唯一"
LEASE_EXCLUSIVE = "租约互斥"
EVENTS_APPEND_ONLY = "事件只追加"
APPROVAL_GATED = "审批未过不落库"


@dataclass(frozen=True)
class InvariantViolation:
    """一条不变量被违反的结论。"""

    invariant: str
    subject: str
    detail: str

    def __str__(self) -> str:
        return "［{}］{}：{}".format(self.invariant, self.subject, self.detail)


def check_idempotency_unique(tasks: list[TaskRecord]) -> list[InvariantViolation]:
    """查幂等键唯一。返回空列表表示这条不变量成立。"""
    if check_idempotency_keys_unique(tasks):
        return []
    seen: set[str] = set()
    for task in tasks:
        key = task.idempotency_key
        if key is None:
            continue
        if key in seen:
            return [
                InvariantViolation(
                    invariant=IDEMPOTENCY_UNIQUE,
                    subject=task.id,
                    detail="幂等键 {} 已经挂在别的任务票上".format(key),
                )
            ]
        seen.add(key)
    return []


def check_lease_mutual_exclusion(
    leases: list[LeaseRecord],
) -> list[InvariantViolation]:
    """查租约互斥。返回空列表表示这条不变量成立。"""
    if check_lease_holders_exclusive(leases):
        return []
    holders: dict[str, str] = {}
    for lease in leases:
        if lease.status != LEASE_ACTIVE:
            continue
        if lease.task_id in holders:
            return [
                InvariantViolation(
                    invariant=LEASE_EXCLUSIVE,
                    subject=lease.task_id,
                    detail="租约 {} 与租约 {} 同时持有这张任务".format(
                        holders[lease.task_id], lease.id
                    ),
                )
            ]
        holders[lease.task_id] = lease.id
    return []


def check_event_append_only(
    events: list[EventRecord], baseline: list[EventRecord] | None = None
) -> list[InvariantViolation]:
    """查事件只追加。返回空列表表示这条不变量成立。"""
    violations: list[InvariantViolation] = []
    last_seq = 0
    for event in events:
        if event.seq <= last_seq:
            violations.append(
                InvariantViolation(
                    invariant=EVENTS_APPEND_ONLY,
                    subject="事件 {}".format(event.seq),
                    detail="事件序号没有严格递增，上一条是 {}".format(last_seq),
                )
            )
            break
        last_seq = event.seq

    if baseline is None:
        return violations

    by_seq = {event.seq: event for event in events}
    for old in baseline:
        current = by_seq.get(old.seq)
        if current is None:
            violations.append(
                InvariantViolation(
                    invariant=EVENTS_APPEND_ONLY,
                    subject="事件 {}".format(old.seq),
                    detail="基线里的事件被删掉了",
                )
            )
        elif event_fingerprint(current) != event_fingerprint(old):
            violations.append(
                InvariantViolation(
                    invariant=EVENTS_APPEND_ONLY,
                    subject="事件 {}".format(old.seq),
                    detail="基线里的事件内容被改写了",
                )
            )
    return violations


def check_approval_gated_write(
    approvals: list[ApprovalRecord], written_gate_ids: list[str]
) -> list[InvariantViolation]:
    """查审批未过不落库。返回空列表表示这条不变量成立。"""
    if check_approval_gate(approvals, written_gate_ids):
        return []
    granted = {
        approval.id for approval in approvals if approval.status == APPROVAL_GRANTED
    }
    by_id = {approval.id: approval for approval in approvals}
    violations: list[InvariantViolation] = []
    for gate_id in written_gate_ids:
        if gate_id in granted:
            continue
        approval = by_id.get(gate_id)
        if approval is None:
            detail = "闸门 {} 没有审批记录，不能落库".format(gate_id)
        else:
            detail = "闸门 {} 的审批状态是「{}」，不能落库".format(
                gate_id, approval.status
            )
        violations.append(
            InvariantViolation(
                invariant=APPROVAL_GATED,
                subject=gate_id,
                detail=detail,
            )
        )
    return violations


def check_all(
    tasks: list[TaskRecord] | None = None,
    leases: list[LeaseRecord] | None = None,
    events: list[EventRecord] | None = None,
    approvals: list[ApprovalRecord] | None = None,
    written_gate_ids: list[str] | None = None,
    baseline: list[EventRecord] | None = None,
) -> list[InvariantViolation]:
    """四条不变量一起查，返回全部违反项。空列表表示全成立。"""
    violations: list[InvariantViolation] = []
    violations.extend(check_idempotency_unique(tasks or []))
    violations.extend(check_lease_mutual_exclusion(leases or []))
    violations.extend(check_event_append_only(events or [], baseline))
    violations.extend(
        check_approval_gated_write(approvals or [], written_gate_ids or [])
    )
    return violations
