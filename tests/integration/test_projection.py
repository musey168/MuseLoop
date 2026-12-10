"""P0-038：只读投影由事件重放得出，按 ``seq`` 顺序应用。"""

from __future__ import annotations

from museloop.domain.ids import new_id
from museloop.domain.time import now_ms
from museloop.events.bus import EventBus, EventPublisher
from museloop.events.projection import ProjectionStore
from museloop.events.store import EventStore


def _建会话(conn, session_id: str) -> None:
    stamp = now_ms()
    conn.execute(
        "INSERT INTO sessions (id, name, status, backend, workspace_path, "
        "target_status, is_archived, created_at, updated_at) "
        "VALUES (?, ?, '运行中', 'herdr-core', '/tmp', '未启动', 0, ?, ?)",
        (session_id, "会话-{}".format(session_id[:8]), stamp, stamp),
    )


def test_投影由事件重放得出(conn) -> None:
    session_id = new_id()
    _建会话(conn, session_id)
    store = EventStore(conn)
    publisher = EventPublisher(store, EventBus())

    publisher.publish("会话.创建", "会话", session_id, session_id=session_id)
    publisher.publish("会话.目标启动", "会话", session_id, session_id=session_id)

    projection = ProjectionStore(conn, store)
    snapshot = projection.rebuild_session(session_id)

    assert snapshot["状态"] == "运行中"
    assert snapshot["目标启停状态"] == "运行中"


def test_重放按序号顺序应用(conn) -> None:
    session_id = new_id()
    _建会话(conn, session_id)
    store = EventStore(conn)
    publisher = EventPublisher(store, EventBus())

    publisher.publish("会话.创建", "会话", session_id, session_id=session_id)
    publisher.publish("会话.暂停", "会话", session_id, session_id=session_id)
    publisher.publish("会话.目标启动", "会话", session_id, session_id=session_id)
    publisher.publish("会话.目标暂停", "会话", session_id, session_id=session_id)

    projection = ProjectionStore(conn, store)
    snapshot = projection.rebuild_session(session_id)

    assert snapshot["状态"] == "暂停"
    assert snapshot["目标启停状态"] == "已暂停"


def test_重放幂等(conn) -> None:
    session_id = new_id()
    _建会话(conn, session_id)
    store = EventStore(conn)
    publisher = EventPublisher(store, EventBus())
    publisher.publish("会话.创建", "会话", session_id, session_id=session_id)
    publisher.publish("会话.暂停", "会话", session_id, session_id=session_id)

    projection = ProjectionStore(conn, store)
    first = projection.rebuild_session(session_id)
    second = projection.rebuild_session(session_id)
    third = projection.rebuild_session(session_id)

    assert first == second == third


def test_重建后的投影写回投影列(conn) -> None:
    session_id = new_id()
    _建会话(conn, session_id)
    store = EventStore(conn)
    publisher = EventPublisher(store, EventBus())
    publisher.publish("会话.创建", "会话", session_id, session_id=session_id)
    publisher.publish("会话.关闭", "会话", session_id, session_id=session_id)

    projection = ProjectionStore(conn, store)
    projection.rebuild_session(session_id)

    stored = conn.execute(
        "SELECT current_state FROM sessions WHERE id = ?", (session_id,)
    ).fetchone()
    assert stored["current_state"] is not None
    assert "已结束" in stored["current_state"]
    assert projection.read_session(session_id)["状态"] == "已结束"


def test_重建全部会话(conn) -> None:
    store = EventStore(conn)
    publisher = EventPublisher(store, EventBus())
    for _ in range(3):
        session_id = new_id()
        _建会话(conn, session_id)
        publisher.publish("会话.创建", "会话", session_id, session_id=session_id)

    projection = ProjectionStore(conn, store)
    result = projection.rebuild_all()

    assert len(result) == 3
    assert all(snapshot["状态"] == "运行中" for snapshot in result.values())
