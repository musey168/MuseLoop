"""P0-036：结构升级器。旧数据目录启动能自动升到最新结构。"""

from __future__ import annotations

import shutil
import sqlite3
from pathlib import Path

import pytest

from museloop.adapters.db.connection import open_db
from museloop.adapters.db.migrator import (
    CURRENT_VERSION,
    applied_versions,
    current_version,
    migrate,
)
from museloop.adapters.db.schema import TABLE_NAMES
from museloop.domain.errors import MigrationError


def _建旧版本库(path: Path) -> None:
    """造一个 v1 的旧数据目录：只有初始结构，没有 schema_version。"""
    source = Path(__file__).resolve().parents[2] / "src/museloop/adapters/db/migrations/001_初始结构.sql"
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path)
    try:
        for statement in _split(source.read_text(encoding="utf-8")):
            conn.execute(statement)
    finally:
        conn.close()


def _split(text: str) -> list[str]:
    statements: list[str] = []
    buffer: list[str] = []
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("--"):
            continue
        buffer.append(line)
        if sqlite3.complete_statement("\n".join(buffer)):
            statements.append("\n".join(buffer).strip())
            buffer = []
    return statements


def test_新库一次建到最新结构(db_path: Path) -> None:
    conn = open_db(db_path)
    version = migrate(conn, db_path)
    assert version == CURRENT_VERSION
    conn.close()


def test_旧数据目录启动自动升级(db_path: Path) -> None:
    _建旧版本库(db_path)
    conn = open_db(db_path)
    assert current_version(conn) == 0

    version = migrate(conn, db_path)

    assert version == CURRENT_VERSION
    # v6 才有的列全都在
    columns = {row["name"] for row in conn.execute("PRAGMA table_info(tasks)")}
    assert "idempotency_key" in columns
    assert "parallel_group" in columns
    assert "evidence_refs" in columns
    columns = {row["name"] for row in conn.execute("PRAGMA table_info(sessions)")}
    assert "current_state" in columns
    conn.close()


def test_旧库里的数据升级后还在(db_path: Path) -> None:
    _建旧版本库(db_path)
    conn = open_db(db_path)
    conn.execute(
        "INSERT INTO tasks (id, title, status, priority, created_at, updated_at) "
        "VALUES ('old-task', '旧库里的任务', '待认领', 50, 1, 1)"
    )
    conn.commit()
    conn.close()

    conn2 = open_db(db_path)
    migrate(conn2, db_path)
    row = conn2.execute("SELECT title FROM tasks WHERE id = 'old-task'").fetchone()
    assert row is not None
    assert row["title"] == "旧库里的任务"
    conn2.close()


def test_迁移脚本幂等跑两遍不报错(db_path: Path) -> None:
    conn = open_db(db_path)
    first = migrate(conn, db_path)
    second = migrate(conn, db_path)
    assert first == second == CURRENT_VERSION
    # 版本记录没有重复
    assert applied_versions(conn) == [1, 2, 3, 4, 5, 6]
    conn.close()


def test_已是最新结构的库再迁移动手不改(db_path: Path) -> None:
    conn = open_db(db_path)
    migrate(conn, db_path)
    conn.execute("INSERT INTO tasks (id, title, status, priority, created_at, updated_at) "
                 "VALUES ('t1', '留着', '待认领', 50, 1, 1)")
    conn.commit()
    conn.close()

    conn2 = open_db(db_path)
    migrate(conn2, db_path)
    row = conn2.execute("SELECT title FROM tasks WHERE id = 't1'").fetchone()
    assert row["title"] == "留着"
    conn2.close()


def test_迁移前先备份(db_path: Path) -> None:
    conn = open_db(db_path)
    migrate(conn, db_path)
    conn.close()
    assert (db_path.parent / "museloop.db.bak").exists()


def test_迁移失败回滚到备份不留半截库(db_path: Path, monkeypatch) -> None:
    from museloop.adapters.db import migrator

    conn = open_db(db_path)
    migrate(conn, db_path)
    conn.execute("INSERT INTO tasks (id, title, status, priority, created_at, updated_at) "
                 "VALUES ('keep-me', '要保住的任务', '待认领', 50, 1, 1)")
    conn.commit()

    # 造一个跑不动的迁移脚本：加一列，再往一张不存在的表里写
    broken = migrator.MIGRATIONS_DIR / "099_故意跑不通.sql"
    broken.write_text(
        "ALTER TABLE tasks ADD COLUMN 坏列 TEXT;\n"
        "INSERT INTO 不存在的表 VALUES (1);\n",
        encoding="utf-8",
    )
    try:
        with pytest.raises(MigrationError):
            migrator.migrate(conn, db_path)
    finally:
        broken.unlink()
    conn.close()

    # 库没坏，数据还在
    conn2 = open_db(db_path)
    row = conn2.execute("SELECT title FROM tasks WHERE id = 'keep-me'").fetchone()
    assert row is not None
    assert row["title"] == "要保住的任务"
    columns = {r["name"] for r in conn2.execute("PRAGMA table_info(tasks)")}
    assert "坏列" not in columns
    conn2.close()


def test_升级后表还是齐的(db_path: Path) -> None:
    _建旧版本库(db_path)
    conn = open_db(db_path)
    migrate(conn, db_path)
    tables = {
        row["name"]
        for row in conn.execute("SELECT name FROM sqlite_master WHERE type='table'")
    }
    assert set(TABLE_NAMES) <= tables
    conn.close()
