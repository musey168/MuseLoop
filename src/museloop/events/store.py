"""事件存储：往 ``events`` 表追加，只插不改不删。

``events`` 表上挂了触发器，更新与删除会被数据库直接拒绝，
不靠应用层的自觉（见 ``museloop/adapters/db/schema.py`` 里的触发器定义）。
"""

from __future__ import annotations

import sqlite3
from typing import Any, Iterator

from museloop.domain.events import Event, validate_event_type
from museloop.domain.ids import new_id
from museloop.domain.time import now_ms


class EventStore:
    """事件流的读写面。"""

    def __init__(self, conn: sqlite3.Connection) -> None:
        self.conn = conn

    def append(
        self,
        event_type: str,
        aggregate_type: str,
        aggregate_id: str,
        payload: dict[str, Any] | None = None,
        session_id: str | None = None,
        project_id: str | None = None,
        actor: str = "系统",
        ts: int | None = None,
        event_id: str | None = None,
    ) -> Event:
        """追加一条事件，返回带 ``seq`` 的事件对象。

        ``event_id`` 传相同的值就是幂等重放：同一条事件不会写两遍。
        """
        validate_event_type(event_type)
        event = Event(
            id=event_id or new_id(),
            event_type=event_type,
            aggregate_type=aggregate_type,
            aggregate_id=aggregate_id,
            payload=payload or {},
            session_id=session_id,
            project_id=project_id,
            actor=actor,
            ts=now_ms() if ts is None else ts,
        )
        cursor = self.conn.execute(
            "INSERT INTO events "
            "(id, event_type, aggregate_type, aggregate_id, session_id, project_id,"
            " actor, payload, ts) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) "
            "ON CONFLICT(id) DO NOTHING",
            (
                event.id,
                event.event_type,
                event.aggregate_type,
                event.aggregate_id,
                event.session_id,
                event.project_id,
                event.actor,
                event.to_payload_json(),
                event.ts,
            ),
        )
        if cursor.rowcount == 0:
            row = self.conn.execute(
                "SELECT * FROM events WHERE id = ?", (event.id,)
            ).fetchone()
            return Event.from_row(row)
        seq = cursor.lastrowid
        return Event(
            seq=seq,
            id=event.id,
            event_type=event.event_type,
            aggregate_type=event.aggregate_type,
            aggregate_id=event.aggregate_id,
            session_id=event.session_id,
            project_id=event.project_id,
            actor=event.actor,
            payload=event.payload,
            ts=event.ts,
        )

    def get(self, event_id: str) -> Event | None:
        """按事件 id 取一条。"""
        row = self.conn.execute("SELECT * FROM events WHERE id = ?", (event_id,)).fetchone()
        return Event.from_row(row) if row else None

    def iter_all(self, after_seq: int = 0) -> Iterator[Event]:
        """按 ``seq`` 顺序读全部事件。"""
        for row in self.conn.execute(
            "SELECT * FROM events WHERE seq > ? ORDER BY seq", (after_seq,)
        ):
            yield Event.from_row(row)

    def iter_for_aggregate(
        self, aggregate_type: str, aggregate_id: str, after_seq: int = 0
    ) -> Iterator[Event]:
        """按对象回放：某个聚合根的全部事件，按 ``seq`` 顺序。"""
        for row in self.conn.execute(
            "SELECT * FROM events WHERE aggregate_type = ? AND aggregate_id = ? "
            "AND seq > ? ORDER BY seq",
            (aggregate_type, aggregate_id, after_seq),
        ):
            yield Event.from_row(row)

    def iter_for_session(self, session_id: str, after_seq: int = 0) -> Iterator[Event]:
        """回放一个会话内的全部事件，按 ``seq`` 顺序（P0-032）。"""
        for row in self.conn.execute(
            "SELECT * FROM events WHERE session_id = ? AND seq > ? ORDER BY seq",
            (session_id, after_seq),
        ):
            yield Event.from_row(row)

    def iter_in_time_range(
        self, start_ts: int, end_ts: int, after_seq: int = 0
    ) -> Iterator[Event]:
        """按时间回放：给一个时间区间，取区间内的事件。"""
        for row in self.conn.execute(
            "SELECT * FROM events WHERE ts >= ? AND ts <= ? AND seq > ? ORDER BY seq",
            (start_ts, end_ts, after_seq),
        ):
            yield Event.from_row(row)

    def iter_by_type(self, event_type: str, after_seq: int = 0) -> Iterator[Event]:
        """按事件类型检索。"""
        for row in self.conn.execute(
            "SELECT * FROM events WHERE event_type = ? AND seq > ? ORDER BY seq",
            (event_type, after_seq),
        ):
            yield Event.from_row(row)

    def count(self) -> int:
        """事件总数。"""
        return int(self.conn.execute("SELECT COUNT(*) FROM events").fetchone()[0])
