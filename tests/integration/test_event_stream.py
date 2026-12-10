"""P0-034：事件流。各处事件能被订阅方收到并留档，可重放且幂等。"""

from __future__ import annotations

import sqlite3

import pytest

from museloop.domain.ids import new_id
from museloop.domain.time import now_ms
from museloop.events.bus import EventBus, EventPublisher
from museloop.events.store import EventStore


@pytest.fixture()
def store(conn) -> EventStore:
    return EventStore(conn)


@pytest.fixture()
def publisher(store) -> EventPublisher:
    return EventPublisher(store, EventBus())


def test_订阅方能收到事件(store, publisher) -> None:
    bus = publisher.bus
    received = []
    bus.subscribe(received.append)

    publisher.publish("会话.创建", "会话", "s1", {"名称": "甲"})

    assert len(received) == 1
    assert received[0].event_type == "会话.创建"
    assert received[0].payload == {"名称": "甲"}


def test_事件落库留档(store, publisher) -> None:
    publisher.publish("任务.认领", "任务", "t1", {"标题": "甲"})
    stored = store.get(store.conn.execute("SELECT id FROM events").fetchone()["id"])
    assert stored is not None
    assert stored.event_type == "任务.认领"
    assert stored.aggregate_type == "任务"
    assert stored.aggregate_id == "t1"


def test_事件不能改也不能删(conn, store) -> None:
    event = store.append("会话.创建", "会话", "s1")
    with pytest.raises(sqlite3.IntegrityError):
        conn.execute("UPDATE events SET payload = '{}' WHERE seq = ?", (event.seq,))
    with pytest.raises(sqlite3.IntegrityError):
        conn.execute("DELETE FROM events WHERE seq = ?", (event.seq,))


def test_重放幂等(publisher, store) -> None:
    """同一批事件重放两次，事件条数与投影结果都一样。"""
    session_id = new_id()
    for index in range(3):
        publisher.publish(
            "会话.创建" if index == 0 else "任务.认领",
            "会话" if index == 0 else "任务",
            session_id if index == 0 else new_id(),
            {"序号": index},
            session_id=session_id,
        )
    first_count = store.count()
    first = list(store.iter_for_session(session_id))

    # 用同样的事件 id 再发一遍（幂等重放）
    for event in first:
        store.append(
            event_type=event.event_type,
            aggregate_type=event.aggregate_type,
            aggregate_id=event.aggregate_id,
            payload=event.payload,
            session_id=event.session_id,
            actor=event.actor,
            ts=event.ts,
            event_id=event.id,
        )

    assert store.count() == first_count
    assert [e.id for e in store.iter_for_session(session_id)] == [e.id for e in first]


def test_按时间回放一次任务的全部事件(store, publisher) -> None:
    task_id = new_id()
    base = now_ms()
    for index in range(3):
        publisher.publish(
            "任务.认领", "任务", task_id, {"步骤": index},
            ts=base + index * 100,
        )
    # 事件流之外再写一条别的任务的事件，不该混进来
    publisher.publish("任务.认领", "任务", new_id(), {"步骤": "别的"}, ts=base + 50)

    replayed = list(store.iter_for_aggregate("任务", task_id))
    assert [e.payload["步骤"] for e in replayed] == [0, 1, 2]
    assert [e.seq for e in replayed] == sorted(e.seq for e in replayed)


def test_按时间区间回放(store, publisher) -> None:
    base = now_ms()
    for index in range(5):
        publisher.publish("任务.认领", "任务", new_id(), {"步骤": index}, ts=base + index * 10)

    window = list(store.iter_in_time_range(base + 10, base + 30))
    assert [e.payload["步骤"] for e in window] == [1, 2, 3]


def test_按类型检索(store, publisher) -> None:
    publisher.publish("会话.创建", "会话", "s1")
    publisher.publish("会话.关闭", "会话", "s2")
    publisher.publish("任务.认领", "任务", "t1")

    closed = list(store.iter_by_type("会话.关闭"))
    assert len(closed) == 1
    assert closed[0].aggregate_id == "s2"


def test_退订之后不再收到(store, publisher) -> None:
    received = []
    subscription = publisher.bus.subscribe(received.append)
    publisher.publish("会话.创建", "会话", "s1")
    subscription.unsubscribe()
    publisher.publish("会话.关闭", "会话", "s1")
    assert len(received) == 1


def test_订阅方出错不影响别人(store, publisher) -> None:
    received = []

    def 坏订阅方(event):
        raise RuntimeError("订阅方炸了")

    publisher.bus.subscribe(坏订阅方)
    publisher.bus.subscribe(received.append)
    publisher.publish("会话.创建", "会话", "s1")
    assert len(received) == 1


def test_事件类型不合法被拒(store) -> None:
    from museloop.domain.errors import EventTypeError

    with pytest.raises(EventTypeError):
        store.append("session.created", "会话", "s1")
