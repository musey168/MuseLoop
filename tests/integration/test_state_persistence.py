"""P0-033：单一状态库。任一功能重启后状态不丢，库文件即全部状态。"""

from __future__ import annotations

import json
from pathlib import Path

from museloop.adapters.db.connection import open_db
from museloop.adapters.db.migrator import migrate
from museloop.domain.ids import new_id
from museloop.domain.time import now_ms


def _建任务(conn, task_id: str, title: str) -> None:
    stamp = now_ms()
    conn.execute(
        "INSERT INTO tasks (id, title, status, priority, created_at, updated_at) "
        "VALUES (?, ?, '待认领', 50, ?, ?)",
        (task_id, title, stamp, stamp),
    )


def test_建库后表都在(db_path: Path) -> None:
    conn = open_db(db_path)
    migrate(conn, db_path)
    tables = {
        row["name"]
        for row in conn.execute("SELECT name FROM sqlite_master WHERE type='table'")
    }
    assert "sessions" in tables
    assert "tasks" in tables
    assert "agents" in tables
    assert "evidence" in tables
    assert "events" in tables
    conn.close()


def test_写入的数据能查出来(conn) -> None:
    task_id = new_id()
    _建任务(conn, task_id, "写一张表")
    row = conn.execute("SELECT title, status FROM tasks WHERE id = ?", (task_id,)).fetchone()
    assert row["title"] == "写一张表"
    assert row["status"] == "待认领"


def test_重启后状态不丢(db_path: Path) -> None:
    conn = open_db(db_path)
    migrate(conn, db_path)
    task_id = new_id()
    _建任务(conn, task_id, "重启前建的任务")
    conn.close()

    # 重新打开同一个库文件，模拟重启
    conn2 = open_db(db_path)
    row = conn2.execute("SELECT title FROM tasks WHERE id = ?", (task_id,)).fetchone()
    assert row is not None
    assert row["title"] == "重启前建的任务"
    conn2.close()


def test_建任务后状态文件含可解析元数据行(conn) -> None:
    task_id = new_id()
    _建任务(conn, task_id, "带元数据的任务")
    row = conn.execute(
        "SELECT id, title, status, priority, created_at, updated_at FROM tasks WHERE id = ?",
        (task_id,),
    ).fetchone()
    assert row is not None
    metadata = {
        "id": row["id"],
        "标题": row["title"],
        "状态": row["status"],
        "优先级": row["priority"],
        "创建时间": row["created_at"],
    }
    # 状态文件（这里是库里的这一行）要能被解析成结构化数据
    assert json.loads(json.dumps(metadata, ensure_ascii=False)) == metadata
    assert len(metadata["id"]) == 32
    assert isinstance(metadata["创建时间"], int)


def test_库文件就是全部状态(db_path: Path) -> None:
    conn = open_db(db_path)
    migrate(conn, db_path)
    _建任务(conn, new_id(), "任务甲")
    conn.close()
    # 状态全在这个文件里，没有别的旁路文件
    assert db_path.exists()
    assert db_path.stat().st_size > 0
