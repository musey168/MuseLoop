"""数据库行到不变量模型的映射。

这一层只做形状转换，不碰 SQLite：调用方把 ``conn.execute(...)`` 的结果
喂进来，拿到的是可判定的记录对象。这样 ``core`` 层不依赖数据库驱动。
"""

from __future__ import annotations

import json
from typing import Any, Iterable, Mapping

from museloop.core.invariants.model import (
    ApprovalRecord,
    EventRecord,
    LeaseRecord,
    TaskRecord,
)


def _get(row: Any, key: str, default: Any = None) -> Any:
    """从行里取一列，兼容 ``sqlite3.Row`` 与普通字典。"""
    try:
        return row[key]
    except (KeyError, IndexError, TypeError):
        return default


def tasks_from_rows(rows: Iterable[Any]) -> list[TaskRecord]:
    """``tasks`` 表的行转成任务记录。"""
    return [
        TaskRecord(
            id=_get(row, "id", ""),
            idempotency_key=_get(row, "idempotency_key"),
            lease_id=_get(row, "lease_id"),
            status=_get(row, "status", "待认领"),
        )
        for row in rows
    ]


def leases_from_rows(rows: Iterable[Any]) -> list[LeaseRecord]:
    """``leases`` 表的行转成租约记录。"""
    return [
        LeaseRecord(
            id=_get(row, "id", ""),
            task_id=_get(row, "task_id", ""),
            agent_id=_get(row, "agent_id", ""),
            status=_get(row, "status", "持有中"),
        )
        for row in rows
    ]


def events_from_rows(rows: Iterable[Any]) -> list[EventRecord]:
    """``events`` 表的行转成事件记录。载荷是库里的 JSON 文本。"""
    events: list[EventRecord] = []
    for row in rows:
        raw_payload = _get(row, "payload", "{}")
        if isinstance(raw_payload, str):
            try:
                payload = json.loads(raw_payload)
            except json.JSONDecodeError:
                payload = {}
        elif isinstance(raw_payload, Mapping):
            payload = dict(raw_payload)
        else:
            payload = {}
        events.append(
            EventRecord(
                seq=int(_get(row, "seq", 0)),
                id=_get(row, "id", ""),
                event_type=_get(row, "event_type", ""),
                aggregate_type=_get(row, "aggregate_type", ""),
                aggregate_id=_get(row, "aggregate_id", ""),
                payload=payload,
            )
        )
    return events


def approvals_from_rows(rows: Iterable[Any]) -> list[ApprovalRecord]:
    """``approvals`` 表的行转成审批记录。"""
    return [
        ApprovalRecord(
            id=_get(row, "id", ""),
            gate_name=_get(row, "gate_name", ""),
            status=_get(row, "status", "待批"),
        )
        for row in rows
    ]
