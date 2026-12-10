"""哨兵与不变量在真身 SQLite 上的集成测试（ADR-0001：连真身，不用桩后端）。

验收条对到测试名：

- P0-089「影子模式下只产出漂移回执，不改状态」
  → ``test_哨兵往真库写告警但任务状态不变``、
    ``test_哨兵不改事件流``
- P0-093「形式化模型检查通过，反例配置能复现」
  → ``test_真库里的四条不变量都能查``、
    ``test_真库里的反例也能复现``
- P1-052「采完事件后状态里出现投影且不给运行权限」
  → ``test_观测投影落进真库且不带运行权限``
"""

from __future__ import annotations

import json
import sqlite3

import pytest

from museloop.core.invariants import (
    TaskRecord,
    check_all,
    events_from_rows,
    leases_from_rows,
    load_counterexamples,
    reproduce,
    tasks_from_rows,
)
from museloop.core.invariants.observation import (
    ObservationEvent,
    observe_reliability,
)
from museloop.core.projection.sentinel import (
    MODE_SHADOW,
    ProgressSnapshot,
    SentinelPolicy,
    to_alert_rows,
    watch,
)
from museloop.domain.time import now_ms


def _建任务(conn, 任务id: str = "任务甲", 幂等键: str | None = None) -> None:
    conn.execute(
        "INSERT INTO tasks (id, title, status, idempotency_key, created_at, updated_at)"
        " VALUES (?, ?, ?, ?, ?, ?)",
        (任务id, "冒烟任务", "待认领", 幂等键, now_ms(), now_ms()),
    )
    conn.commit()


def _建事件(conn, 序号: int, 任务id: str = "任务甲", 载荷: dict | None = None) -> None:
    conn.execute(
        "INSERT INTO events (id, event_type, aggregate_type, aggregate_id, payload, ts)"
        " VALUES (?, ?, ?, ?, ?, ?)",
        (
            "事件{}".format(序号),
            "任务.认领",
            "任务",
            任务id,
            json.dumps(载荷 or {}, ensure_ascii=False),
            now_ms(),
        ),
    )
    conn.commit()


def _任务快照(conn) -> list[tuple]:
    return list(
        conn.execute(
            "SELECT id, status, progress, result, lease_id, updated_at FROM tasks"
            " ORDER BY id"
        )
    )


def test_哨兵往真库写告警但任务状态不变(conn) -> None:
    _建任务(conn)
    改前 = _任务快照(conn)
    事件前 = conn.execute("SELECT COUNT(*) FROM events").fetchone()[0]

    回执 = watch(
        [ProgressSnapshot(task_id="任务甲", expected_progress=1.0, actual_progress=0.1)],
        SentinelPolicy(mode=MODE_SHADOW),
    )
    assert len(回执) == 1

    # 告警是另存的旁证，写进 alerts 表
    for 行 in to_alert_rows(回执):
        conn.execute(
            "INSERT INTO alerts (id, kind, severity, scope_type, scope_id, message,"
            " detail, is_acknowledged, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?)",
            (
                "告警{}".format(行["scope_id"]),
                行["kind"],
                行["severity"],
                行["scope_type"],
                行["scope_id"],
                行["message"],
                行["detail"],
                行["created_at"],
            ),
        )
    conn.commit()

    告警 = conn.execute("SELECT kind, severity, scope_id FROM alerts").fetchall()
    assert len(告警) == 1
    assert 告警[0][0] == "进度偏离"

    # 任务状态一动没动
    assert _任务快照(conn) == 改前
    assert conn.execute("SELECT COUNT(*) FROM events").fetchone()[0] == 事件前


def test_哨兵不改事件流(conn) -> None:
    _建任务(conn)
    _建事件(conn, 1)
    事件前 = list(conn.execute("SELECT seq, id, event_type, payload FROM events"))

    watch(
        [ProgressSnapshot(task_id="任务甲", expected_progress=1.0, actual_progress=0.0)],
        SentinelPolicy(mode=MODE_SHADOW),
    )

    assert list(conn.execute("SELECT seq, id, event_type, payload FROM events")) == 事件前


def test_观测投影落进真库且不带运行权限(conn) -> None:
    _建任务(conn)
    _建事件(conn, 1)
    _建事件(conn, 2)
    事件 = [
        ObservationEvent(
            seq=row[0],
            event_type=row[1],
            aggregate_id=row[2],
            ts=row[3],
        )
        for row in conn.execute(
            "SELECT seq, event_type, aggregate_id, ts FROM events ORDER BY seq"
        )
    ]

    投影 = observe_reliability(事件, "智能体一", "终端一")
    行 = 投影.to_dict()
    conn.execute(
        "INSERT INTO monitor_polls (id, agent_id, terminal_id, poll_kind, status,"
        " latency_ms, detail, polled_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
        (
            "观测一",
            行["agent_id"],
            行["terminal_id"],
            行["poll_kind"],
            行["status"],
            行["latency_ms"],
            行["detail"],
            行["polled_at"],
        ),
    )
    conn.commit()

    落库 = conn.execute(
        "SELECT poll_kind, status, detail FROM monitor_polls WHERE id = ?", ("观测一",)
    ).fetchone()
    assert 落库[0] == "可靠性"
    assert 落库[1] == "正常"
    细节 = json.loads(落库[2])
    assert 细节["给运行权限"] is False
    assert 投影.grants_execution_authority is False


def test_真库里的四条不变量都能查(conn) -> None:
    _建任务(conn, "任务甲", "派工-001")
    conn.execute(
        "INSERT INTO leases (id, task_id, agent_id, token, status, created_at, updated_at)"
        " VALUES (?, ?, ?, ?, ?, ?, ?)",
        ("租约一", "任务甲", "智能体一", "令牌一", "持有中", now_ms(), now_ms()),
    )
    _建事件(conn, 1)
    conn.commit()

    任务 = tasks_from_rows(conn.execute("SELECT * FROM tasks"))
    租约 = leases_from_rows(conn.execute("SELECT * FROM leases"))
    事件 = events_from_rows(conn.execute("SELECT * FROM events"))

    违反 = check_all(tasks=任务, leases=租约, events=事件)
    assert 违反 == []


def test_真库里的反例也能复现(conn) -> None:
    """把反例配置搬进真库，复现出来的违反要在真数据上成立。"""
    for 配置 in load_counterexamples():
        违反 = reproduce(配置)
        assert 违反, "反例「{}」在真库路径上没复现".format(配置.name)

    # 真库的幂等键唯一索引本身就拦得住重复派发：写的时候就拒
    _建任务(conn, "任务甲", "派工-001")
    with pytest.raises(sqlite3.IntegrityError):
        _建任务(conn, "任务乙", "派工-001")

    # 检查器是纯判定：给什么行就判什么行，不依赖索引兜底
    任务 = tasks_from_rows(conn.execute("SELECT * FROM tasks"))
    违反 = check_all(tasks=任务)
    assert 违反 == []

    # 人造一份重复的行（迁移、导入等路径可能绕过索引），检查器照样抓得住
    重复行 = list(任务) + [TaskRecord(id="任务乙", idempotency_key="派工-001")]
    违反 = check_all(tasks=重复行)
    assert len(违反) == 1
    assert 违反[0].invariant == "幂等键唯一"
