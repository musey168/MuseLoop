"""只读投影：由事件重放得出的状态，纯逻辑（见 ADR-0003 与 P0-038）。

投影列（如 ``sessions.current_state``）可以由事件流重建，重建时按 ``seq`` 顺序应用。
这里只放归约规则，读库与写库在 ``museloop/events/projection.py``。
"""

from __future__ import annotations

from typing import Any

from museloop.domain.events import (
    SESSION_CLOSED,
    SESSION_CREATED,
    SESSION_PAUSED,
    SESSION_RESUMED,
    SESSION_TARGET_FINISHED,
    SESSION_TARGET_PAUSED,
    SESSION_TARGET_STARTED,
    Event,
)

# 会话投影里各字段的初值
SESSION_INITIAL_STATE = {"状态": "运行中", "目标启停状态": "未启动"}


class SessionStateProjection:
    """会话状态的只读投影：会话事件按序应用，得到当前状态。"""

    def __init__(self) -> None:
        self._state: dict[str, str] = dict(SESSION_INITIAL_STATE)

    def apply(self, event: Event) -> None:
        """应用一条会话事件。其它聚合根的事件不影响这个投影。"""
        if event.aggregate_type != "会话":
            return
        if event.event_type == SESSION_CREATED:
            self._state["状态"] = "运行中"
        elif event.event_type == SESSION_PAUSED:
            self._state["状态"] = "暂停"
        elif event.event_type == SESSION_RESUMED:
            self._state["状态"] = "运行中"
        elif event.event_type == SESSION_CLOSED:
            self._state["状态"] = "已结束"
        elif event.event_type == SESSION_TARGET_STARTED:
            self._state["目标启停状态"] = "运行中"
        elif event.event_type == SESSION_TARGET_PAUSED:
            self._state["目标启停状态"] = "已暂停"
        elif event.event_type == SESSION_TARGET_FINISHED:
            self._state["目标启停状态"] = "未启动"

    def snapshot(self) -> dict[str, Any]:
        """当前投影快照。"""
        return dict(self._state)
