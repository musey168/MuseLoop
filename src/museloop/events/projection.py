"""只读投影：由事件重放得出（P0-038）。

投影列（如 ``sessions.current_state``）可以由事件流重建，
重建时按 ``seq`` 顺序应用。
"""

from __future__ import annotations

import json
import sqlite3
from typing import Any

from museloop.domain.events import Event
from museloop.domain.projection import SessionStateProjection
from museloop.events.store import EventStore


class ProjectionStore:
    """投影的读写面。"""

    def __init__(self, conn: sqlite3.Connection, store: EventStore | None = None) -> None:
        self.conn = conn
        self.store = store or EventStore(conn)

    def rebuild_session(self, session_id: str) -> dict[str, Any]:
        """重放一个会话的全部事件，重建它的投影状态。

        重放是幂等的：同样的事件重放几次，得到的投影一样。
        """
        projection = SessionStateProjection()
        for event in self.store.iter_for_aggregate("会话", session_id):
            projection.apply(event)
        snapshot = projection.snapshot()
        self.conn.execute(
            "UPDATE sessions SET current_state = ?, updated_at = ? WHERE id = ?",
            (json.dumps(snapshot, ensure_ascii=False, sort_keys=True), _now_ms(), session_id),
        )
        return snapshot

    def rebuild_all(self) -> dict[str, dict[str, Any]]:
        """重建所有会话的投影，返回每个会话的投影状态。"""
        result: dict[str, dict[str, Any]] = {}
        for row in self.conn.execute("SELECT id FROM sessions").fetchall():
            result[row["id"]] = self.rebuild_session(row["id"])
        return result

    def read_session(self, session_id: str) -> dict[str, Any] | None:
        """读一个会话当前的投影状态。"""
        row = self.conn.execute(
            "SELECT current_state FROM sessions WHERE id = ?", (session_id,)
        ).fetchone()
        if row is None or row["current_state"] is None:
            return None
        return json.loads(row["current_state"])


def _now_ms() -> int:
    from museloop.domain.time import now_ms

    return now_ms()
