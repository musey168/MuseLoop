"""事件：所有状态变化的追加流，只写不改，可以重放（见 ADR-0003）。

事件类型命名统一 ``聚合根.动作``，聚合根用中文（``会话`` / ``任务`` / ``流程运行`` …）。
"""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from typing import Any

from museloop.domain.errors import EventTypeError

# 会话事件里影响只读投影的那几个（投影见 ``domain/projection.py``）
SESSION_CREATED = "会话.创建"
SESSION_CLOSED = "会话.关闭"
SESSION_PAUSED = "会话.暂停"
SESSION_RESUMED = "会话.恢复"
SESSION_TARGET_STARTED = "会话.目标启动"
SESSION_TARGET_PAUSED = "会话.目标暂停"
SESSION_TARGET_FINISHED = "会话.目标完成"


def validate_event_type(event_type: str) -> str:
    """校验事件类型是不是 ``聚合根.动作``，聚合根必须是中文。

    返回原值，不合法时抛 :class:`EventTypeError`。
    """
    if not isinstance(event_type, str) or event_type.count(".") != 1:
        raise EventTypeError("事件类型必须是「聚合根.动作」：{}".format(event_type))
    aggregate, action = event_type.split(".")
    if not aggregate or not action:
        raise EventTypeError("事件类型必须是「聚合根.动作」：{}".format(event_type))
    if not all("一" <= ch <= "鿿" for ch in aggregate):
        raise EventTypeError("聚合根必须用中文：{}".format(event_type))
    return event_type


@dataclass(frozen=True)
class Event:
    """一条事件。``seq`` 由库自增给出，全局有序。"""

    id: str
    event_type: str
    aggregate_type: str
    aggregate_id: str
    payload: dict[str, Any] = field(default_factory=dict)
    session_id: str | None = None
    project_id: str | None = None
    actor: str = "系统"
    ts: int = 0
    seq: int = 0

    @classmethod
    def from_row(cls, row: Any) -> "Event":
        """从 ``events`` 表的一行还原。"""
        return cls(
            seq=row["seq"],
            id=row["id"],
            event_type=row["event_type"],
            aggregate_type=row["aggregate_type"],
            aggregate_id=row["aggregate_id"],
            session_id=row["session_id"],
            project_id=row["project_id"],
            actor=row["actor"],
            payload=json.loads(row["payload"]),
            ts=row["ts"],
        )

    def to_payload_json(self) -> str:
        """载荷转成库里存的 JSON 文本。"""
        return json.dumps(self.payload, ensure_ascii=False, sort_keys=True)
