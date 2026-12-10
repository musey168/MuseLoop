"""连接与 WAL：单一真相库，标准库 sqlite3，不引 ORM。"""

from __future__ import annotations

import sqlite3
import subprocess
import sys
import textwrap
from pathlib import Path

import pytest

from museloop.adapters.db.connection import open_db
from museloop.adapters.db.migrator import migrate


def test_库开出来就是WAL模式(db_path: Path) -> None:
    conn = open_db(db_path)
    mode = conn.execute("PRAGMA journal_mode").fetchone()[0]
    assert mode.lower() == "wal"
    conn.close()


def test_父目录不存在会建出来(tmp_path: Path) -> None:
    target = tmp_path / "还没有" / "里面" / "museloop.db"
    conn = open_db(target)
    assert target.exists()
    conn.close()


def test_连接是标准库sqlite3不引ORM(conn) -> None:
    assert isinstance(conn, sqlite3.Connection)


def test_行能按列名取(conn) -> None:
    row = conn.execute("SELECT 1 AS 一").fetchone()
    assert row["一"] == 1


def test_两个进程能同时写同一个库(db_path: Path) -> None:
    """WAL 下一个进程写的时候另一个进程也能读。"""
    conn = open_db(db_path)
    migrate(conn, db_path)
    conn.execute(
        "INSERT INTO tasks (id, title, status, priority, created_at, updated_at) "
        "VALUES ('t1', '先写的', '待认领', 50, 1, 1)"
    )
    conn.commit()

    script = textwrap.dedent(
        """
        import sqlite3, sys
        conn = sqlite3.connect({db!r})
        rows = conn.execute("SELECT title FROM tasks WHERE id = 't1'").fetchall()
        conn.execute(
            "INSERT INTO tasks (id, title, status, priority, created_at, updated_at) "
            "VALUES ('t2', '后写的', '待认领', 50, 1, 1)"
        )
        conn.commit()
        print(rows[0][0] if rows else "没读到")
        """
    ).format(db=str(db_path))
    result = subprocess.run(
        [sys.executable, "-c", script], capture_output=True, text=True, timeout=30
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert "先写的" in result.stdout

    rows = conn.execute("SELECT id FROM tasks ORDER BY id").fetchall()
    assert [r["id"] for r in rows] == ["t1", "t2"]
    conn.close()
